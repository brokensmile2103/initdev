<?php
// Reads the InitDev databases. Shared by the "dev db" commands (cli.php) and the page at http://db.test (index.php).
// SQL typed on the page only ever runs as "initdev_ro", an account that may read and nothing else.

const RO_USER = 'initdev_ro';
const HIDDEN_DBS = ['information_schema', 'performance_schema', 'mysql', 'sys'];
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

function root_dir() { return dirname(__DIR__, 2); }
function read_json($file) { $d = json_decode((string) @file_get_contents($file), true); return is_array($d) ? $d : []; }
function db_port() { $c = read_json(root_dir() . '/config/initdev.json'); return isset($c['ports']['db']) ? (int) $c['ports']['db'] : 3306; }
function qi($name) { return '`' . str_replace('`', '``', $name) . '`'; }

function connect($user, $db = null) {
    $m = mysqli_init();
    $m->options(MYSQLI_OPT_CONNECT_TIMEOUT, 3);
    $m->real_connect('127.0.0.1', $user, '', $db, db_port());
    $m->set_charset('utf8mb4');
    return $m;
}
function admin() { static $m; return $m ?: $m = connect('root'); }
function reader($db = null) {
    static $ready = false;
    // With an anonymous account in MariaDB, any unknown name can log in, so look at who we really are
    try { $m = connect(RO_USER, $db); if ($ready || strpos($m->query('SELECT CURRENT_USER()')->fetch_row()[0], RO_USER . '@') === 0) { $ready = true; return $m; } }
    catch (mysqli_sql_exception $e) { if (!in_array($e->getCode(), [1044, 1045, 1698], true)) { throw $e; } }
    // First use, or a new MariaDB data folder. No FILE, no EXECUTE, no write privilege of any kind.
    foreach (['127.0.0.1', 'localhost'] as $h) {
        admin()->query("CREATE USER IF NOT EXISTS '" . RO_USER . "'@'$h'");
        admin()->query("GRANT SELECT, SHOW VIEW, SHOW DATABASES ON *.* TO '" . RO_USER . "'@'$h'");
    }
    $ready = true;
    return connect(RO_USER, $db);
}
// The read-only account is not enough: MariaDB may let every account write to databases named "test" or "test_...".
// So only statements that read are let through. Comments like /*! ... */ are refused, because MariaDB runs them.
function read_only_sql($sql) {
    if (preg_match('~/\*M?!~i', $sql)) { return false; }
    $s = preg_replace('~^(?:\s+|/\*.*?\*/|(?:--\s|#)[^\n]*(?:\n|$)|\()+~s', '', $sql);
    return (bool) preg_match('~^(SELECT|WITH|SHOW|EXPLAIN|DESCRIBE|DESC|VALUES)\b~i', (string) $s);
}
function rows($m, $sql, $args = []) {
    if (!$args) { return $m->query($sql)->fetch_all(MYSQLI_ASSOC); }
    $s = $m->prepare($sql);
    $s->bind_param(str_repeat('s', count($args)), ...$args);
    $s->execute();
    return $s->get_result()->fetch_all(MYSQLI_ASSOC);
}

// ---------------------------------------------------------------- databases and tables

// Database name => names of the sites that use it. "dev" writes run/sites.json.
function db_sites() {
    $out = [];
    foreach (read_json(root_dir() . '/run/sites.json') as $s) { if (isset($s['db'], $s['name'])) { $out[strtolower($s['db'])][] = $s['name']; } }
    return $out;
}
function databases() {
    $sites = db_sites();
    $out = [];
    foreach (rows(reader(), "SELECT s.schema_name AS name, COUNT(t.table_name) AS tables, COALESCE(SUM(t.data_length + t.index_length), 0) AS size
        FROM information_schema.schemata s LEFT JOIN information_schema.tables t ON t.table_schema = s.schema_name
        GROUP BY s.schema_name ORDER BY s.schema_name") as $r) {
        if (in_array(strtolower($r['name']), HIDDEN_DBS, true) || ($r['name'] === 'test' && !$r['tables'])) { continue; }
        $k = strtolower($r['name']);
        $out[] = ['name' => $r['name'], 'tables' => (int) $r['tables'], 'size' => (int) $r['size'], 'sites' => isset($sites[$k]) ? $sites[$k] : []];
    }
    return $out;
}
function need_db($db) {
    foreach (databases() as $d) { if (strcasecmp($d['name'], (string) $db) === 0) { return $d['name']; } }
    throw new RuntimeException("There is no database named '$db'.");
}

// Counts rows for real. InnoDB's own number is only an estimate, used when counting takes too long.
function count_rows($m, $table, $estimate, $seconds) {
    if ($seconds > 0) {
        try { return [(int) $m->query(sprintf('SET STATEMENT max_statement_time=%.2F FOR SELECT COUNT(*) FROM %s', $seconds, qi($table)))->fetch_row()[0], true]; }
        catch (mysqli_sql_exception $e) { if (!in_array($e->getCode(), [1969, 1317], true)) { return [null, true]; } }
    }
    return [(int) $estimate, false];
}
// $perTable and $total are limits in seconds
function tables($db, $perTable = 1.0, $total = 4.0) {
    $m = reader($db);
    $end = microtime(true) + $total;
    $out = [];
    foreach (rows($m, 'SELECT table_name AS name, table_type AS type, engine, table_collation AS collation, table_rows AS est, data_length AS data, index_length AS idx
        FROM information_schema.tables WHERE table_schema = ? ORDER BY data_length + index_length', [$db]) as $r) {
        $view = $r['type'] === 'VIEW';
        list($n, $exact) = $view ? [null, true] : count_rows($m, $r['name'], $r['est'], min($perTable, $end - microtime(true)));
        $out[] = ['name' => $r['name'], 'view' => $view, 'engine' => $r['engine'], 'collation' => $r['collation'], 'rows' => $n, 'exact' => $exact, 'data' => (int) $r['data'], 'index' => (int) $r['idx']];
    }
    return array_reverse($out);
}

// ['columns' => [name => definition], 'indexes' => ..., 'keys' => ..., 'primary' => [columns]] of every table, or of one
function structure($db, $table = null) {
    $m = reader($db);
    $and = $table === null ? '' : ' AND table_name = ?';
    $args = $table === null ? [$db] : [$db, $table];
    $out = [];
    $get = function ($t) use (&$out) { if (!isset($out[$t])) { $out[$t] = ['columns' => [], 'indexes' => [], 'keys' => [], 'primary' => []]; } };
    foreach (rows($m, "SELECT table_name AS t, column_name AS c, column_type AS type, is_nullable AS nul, column_default AS def, extra, collation_name AS coll
        FROM information_schema.columns WHERE table_schema = ?$and ORDER BY table_name, ordinal_position", $args) as $r) {
        $get($r['t']);
        $out[$r['t']]['columns'][$r['c']] = trim($r['type'] . ($r['nul'] === 'NO' ? ' NOT NULL' : '')
            . ($r['def'] !== null && !($r['def'] === 'NULL') ? " DEFAULT $r[def]" : '') . ($r['extra'] !== '' ? ' ' . $r['extra'] : ''));
    }
    $ix = [];
    foreach (rows($m, "SELECT table_name AS t, index_name AS i, non_unique AS nu, column_name AS c, sub_part AS part, index_type AS type
        FROM information_schema.statistics WHERE table_schema = ?$and ORDER BY table_name, index_name, seq_in_index", $args) as $r) {
        $get($r['t']);
        $ix[$r['t']][$r['i']][] = $r;
        if ($r['i'] === 'PRIMARY') { $out[$r['t']]['primary'][] = $r['c']; }
    }
    foreach ($ix as $t => $list) {
        foreach ($list as $i => $cols) {
            $kind = $i === 'PRIMARY' ? 'PRIMARY' : ($cols[0]['type'] === 'BTREE' ? ($cols[0]['nu'] ? 'INDEX' : 'UNIQUE') : $cols[0]['type']);
            $out[$t]['indexes'][$i] = $kind . ' (' . implode(', ', array_map(function ($c) { return $c['c'] . ($c['part'] ? "($c[part])" : ''); }, $cols)) . ')';
        }
    }
    foreach (rows($m, "SELECT table_name AS t, constraint_name AS k, column_name AS c, referenced_table_name AS rt, referenced_column_name AS rc
        FROM information_schema.key_column_usage WHERE table_schema = ?$and AND referenced_table_name IS NOT NULL ORDER BY table_name, constraint_name, ordinal_position", $args) as $r) {
        $get($r['t']);
        $old = isset($out[$r['t']]['keys'][$r['k']]) ? $out[$r['t']]['keys'][$r['k']] . ', ' : '';
        $out[$r['t']]['keys'][$r['k']] = "$old$r[c] -> $r[rt].$r[rc]";
    }
    return $out;
}

// ---------------------------------------------------------------- marks: what did a migration change?

function mark_file($db) { return root_dir() . '/tmp/db-marks/' . rawurlencode(strtolower($db)) . '.json'; }
function snapshot($db) {
    $st = structure($db);
    $m = reader($db);
    $out = ['time' => time(), 'tables' => []];
    foreach (tables($db, 20.0, 60.0) as $t) {
        $sum = null;
        // Finds changed values when the number of rows stays the same
        if (!$t['view'] && $t['data'] < 64 * 1048576) {
            try { $r = $m->query('CHECKSUM TABLE ' . qi($t['name']))->fetch_row(); $sum = $r[1]; } catch (mysqli_sql_exception $e) { $sum = null; }
        }
        $s = isset($st[$t['name']]) ? $st[$t['name']] : ['columns' => [], 'indexes' => [], 'keys' => []];
        $out['tables'][$t['name']] = ['view' => $t['view'], 'engine' => $t['engine'], 'collation' => $t['collation'], 'rows' => $t['rows'], 'exact' => $t['exact'], 'sum' => $sum,
            'columns' => $s['columns'], 'indexes' => $s['indexes'], 'keys' => $s['keys']];
    }
    return $out;
}
function mark($db) {
    $s = snapshot($db);
    $f = mark_file($db);
    if (!is_dir(dirname($f)) && !@mkdir(dirname($f), 0700, true) && !is_dir(dirname($f))) { throw new RuntimeException('Cannot create ' . dirname($f)); }
    if (@file_put_contents($f, json_encode($s, JSON_INVALID_UTF8_SUBSTITUTE), LOCK_EX) === false) { throw new RuntimeException("Cannot write $f"); }
    return $s;
}
// null without a mark, else ['since' => time, 'tables' => [name => ['state' => added|removed|changed, ...]]]
function diff($db) {
    $old = read_json(mark_file($db));
    if (!isset($old['tables'])) { return null; }
    $new = snapshot($db);
    $out = [];
    foreach ($new['tables'] as $name => $t) {
        if (!isset($old['tables'][$name])) { $out[$name] = ['state' => 'added', 'view' => $t['view'], 'columns' => count($t['columns']), 'rows' => $t['rows'], 'exact' => $t['exact']]; continue; }
        $o = $old['tables'][$name];
        $items = [];
        foreach (['columns' => 'column', 'indexes' => 'index', 'keys' => 'foreign key'] as $k => $what) {
            foreach ($t[$k] as $n => $def) {
                if (!isset($o[$k][$n])) { $items[] = ['change' => 'added', 'what' => $what, 'name' => (string) $n, 'to' => $def]; }
                elseif ($o[$k][$n] !== $def) { $items[] = ['change' => 'changed', 'what' => $what, 'name' => (string) $n, 'from' => $o[$k][$n], 'to' => $def]; }
            }
            foreach ($o[$k] as $n => $def) { if (!isset($t[$k][$n])) { $items[] = ['change' => 'removed', 'what' => $what, 'name' => (string) $n, 'from' => $def]; } }
        }
        foreach (['engine', 'collation'] as $k) { if ($o[$k] !== $t[$k]) { $items[] = ['change' => 'changed', 'what' => $k, 'name' => '', 'from' => (string) $o[$k], 'to' => (string) $t[$k]]; } }
        $structure = count($items) > 0;
        if ($o['rows'] !== $t['rows'] && $o['exact'] && $t['exact']) { $items[] = ['change' => 'changed', 'what' => 'rows', 'name' => '', 'from' => $o['rows'], 'to' => $t['rows']]; }
        // A changed structure changes the checksum too, so it says nothing about the values then
        elseif (!$structure && $o['sum'] !== null && $t['sum'] !== null && $o['sum'] !== $t['sum']) { $items[] = ['change' => 'changed', 'what' => 'values', 'name' => '']; }
        if ($items) { $out[$name] = ['state' => 'changed', 'view' => $t['view'], 'items' => $items]; }
    }
    foreach ($old['tables'] as $name => $o) { if (!isset($new['tables'][$name])) { $out[$name] = ['state' => 'removed', 'view' => $o['view'], 'rows' => $o['rows'], 'exact' => $o['exact']]; } }
    uksort($out, 'strnatcasecmp');
    return ['since' => (int) $old['time'], 'tables' => $out];
}

// ---------------------------------------------------------------- slow queries
// Recorded by MariaDB itself in mysql.slow_log, only while turned on. A restart of MariaDB turns it off.

function slow_state() {
    $v = array_column(rows(admin(), "SHOW GLOBAL VARIABLES WHERE variable_name IN ('slow_query_log', 'long_query_time', 'log_output')"), 'Value', 'Variable_name');
    return ['on' => $v['slow_query_log'] === 'ON' && strpos($v['log_output'], 'TABLE') !== false, 'seconds' => (float) $v['long_query_time']];
}
function slow_on($seconds) {
    $seconds = max(0, min(60, (float) $seconds));
    slow_clear();
    admin()->query("SET GLOBAL log_output = 'TABLE'");
    admin()->query(sprintf('SET GLOBAL long_query_time = %.6F', $seconds));
    admin()->query('SET GLOBAL slow_query_log = 1');
}
function slow_off() {
    admin()->query('SET GLOBAL slow_query_log = 0');
    admin()->query('SET GLOBAL long_query_time = 10');
    admin()->query("SET GLOBAL log_output = 'FILE'");
}
function slow_clear() { admin()->query('TRUNCATE TABLE mysql.slow_log'); }

// The same query with other values becomes the same text
function fingerprint($sql) {
    $s = preg_replace(['~/\*.*?\*/~s', '~(?:--\s|#)[^\n]*~'], ' ', $sql);
    $s = preg_replace('~\'(?:[^\'\\\\]|\\\\.|\'\')*\'|"(?:[^"\\\\]|\\\\.|"")*"~s', '?', (string) $s);
    $s = preg_replace('~\b0x[0-9a-f]+\b|(?<![\w`])-?\d+(?:\.\d+)?(?:e[+-]?\d+)?\b~i', '?', (string) $s);
    $s = trim(preg_replace('~\s+~', ' ', (string) $s), " ;");
    $s = preg_replace('~\(\s*\?(?:\s*,\s*\?)*\s*\)(?:\s*,\s*\(\s*\?(?:\s*,\s*\?)*\s*\))*~', '(?)', $s);
    return $s === null || $s === '' ? $sql : $s;
}
function slow_list($db = null) {
    $max = 20000;
    $args = [RO_USER . '%'];
    $and = '';
    if ($db !== null) { $and = ' AND db = ?'; $args[] = $db; }
    $list = rows(reader(), "SELECT start_time AS at, db, TIME_TO_SEC(query_time) AS sec, rows_sent AS sent, rows_examined AS examined, CONVERT(sql_text USING utf8mb4) AS q
        FROM mysql.slow_log WHERE user_host NOT LIKE ?$and ORDER BY start_time DESC LIMIT $max", $args);
    $out = [];
    foreach ($list as $r) {
        if (preg_match('~^\s*(SET|USE|TRUNCATE TABLE mysql|SHOW GLOBAL VARIABLES|Quit|administrator command)~i', $r['q']) || in_array($r['db'], HIDDEN_DBS, true)) { continue; }
        $p = fingerprint($r['q']);
        $k = "$r[db]\0$p";
        if (!isset($out[$k])) { $out[$k] = ['db' => $r['db'], 'query' => $p, 'count' => 0, 'total' => 0.0, 'max' => -1.0, 'examined' => 0, 'sent' => 0, 'last' => $r['at'], 'sample' => '']; }
        $o = &$out[$k];
        $o['count']++;
        $sec = (float) $r['sec'];
        $o['total'] += $sec;
        if ($sec > $o['max']) { $o['max'] = $sec; $o['sample'] = $r['q']; $o['examined'] = (int) $r['examined']; $o['sent'] = (int) $r['sent']; }
        unset($o);
    }
    usort($out, function ($a, $b) { return $b['total'] <=> $a['total']; });
    return ['list' => array_slice($out, 0, 200), 'capped' => count($list) === $max];
}

// ---------------------------------------------------------------- check: things that make a site slow or break later

// Only reads. Returns a list of ['id' => ..., 'level' => warn|info, ...] and the checks that took too long.
function check($db) {
    $m = reader($db);
    $m->query('SET SESSION max_statement_time = 5');
    $list = [];
    $skipped = [];
    $one = function ($id, $f) use (&$skipped) {
        try { $f(); } catch (mysqli_sql_exception $e) { if (!in_array($e->getCode(), [1969, 1317], true)) { throw $e; } $skipped[] = $id; }
    };
    $tables = [];
    foreach (rows($m, "SELECT table_name AS name, engine, table_collation AS coll FROM information_schema.tables WHERE table_schema = ? AND table_type = 'BASE TABLE' ORDER BY table_name", [$db]) as $r) { $tables[$r['name']] = $r; }
    $st = structure($db);
    $has = function ($t, $cols) use ($tables, $st) { return isset($tables[$t], $st[$t]) && !array_diff($cols, array_keys($st[$t]['columns'])); };

    foreach (array_keys($tables) as $t) {
        if (substr($t, -7) !== 'options' || !$has($t, ['option_name', 'option_value', 'autoload'])) { continue; }
        $q = qi($t);
        $one('autoload', function () use ($m, $q, $t, &$list) {
            // WordPress 6.6 added on, auto and auto-on to the old yes
            $on = "autoload IN ('yes', 'on', 'auto', 'auto-on')";
            $r = $m->query("SELECT COUNT(*), COALESCE(SUM(LENGTH(option_value)), 0) FROM $q WHERE $on")->fetch_row();
            $top = rows($m, "SELECT option_name AS name, LENGTH(option_value) AS size FROM $q WHERE $on ORDER BY LENGTH(option_value) DESC LIMIT 5");
            // The limit that Site Health of WordPress uses
            $list[] = ['id' => 'autoload', 'level' => $r[1] >= 800000 ? 'warn' : 'info', 'table' => $t, 'count' => (int) $r[0], 'size' => (int) $r[1], 'items' => array_map(function ($x) { return ['name' => $x['name'], 'size' => (int) $x['size']]; }, $top)];
        });
        $one('transients', function () use ($m, $q, $t, &$list) {
            $n = (int) $m->query("SELECT COUNT(*) FROM $q WHERE (option_name LIKE '\\_transient\\_timeout\\_%' OR option_name LIKE '\\_site\\_transient\\_timeout\\_%') AND CAST(option_value AS UNSIGNED) < UNIX_TIMESTAMP()")->fetch_row()[0];
            if ($n) { $list[] = ['id' => 'transients', 'level' => $n >= 1000 ? 'warn' : 'info', 'table' => $t, 'count' => $n]; }
        });
        $p = substr($t, 0, -7);
        foreach (['post' => ['posts', 'ID'], 'term' => ['terms', 'term_id'], 'user' => ['users', 'ID'], 'comment' => ['comments', 'comment_ID']] as $k => $o) {
            $meta = "$p{$k}meta";
            $owner = $p . $o[0];
            if (!$has($meta, ["{$k}_id", 'meta_key']) || !$has($owner, [$o[1]])) { continue; }
            $one('orphans', function () use ($m, $meta, $owner, $k, $o, &$list) {
                $n = (int) $m->query('SELECT COUNT(*) FROM ' . qi($meta) . ' a LEFT JOIN ' . qi($owner) . ' b ON b.' . qi($o[1]) . ' = a.' . qi("{$k}_id") . ' WHERE b.' . qi($o[1]) . ' IS NULL')->fetch_row()[0];
                if ($n) { $list[] = ['id' => 'orphans', 'level' => $n >= 1000 ? 'warn' : 'info', 'table' => $meta, 'owner' => $owner, 'count' => $n]; }
            });
        }
    }
    $names = function ($f) use ($tables) { return array_values(array_map('strval', array_keys(array_filter($tables, $f)))); };
    $add = function ($id, $level, $l) use (&$list) { if ($l) { $list[] = ['id' => $id, 'level' => $level, 'items' => array_map(function ($n) { return ['name' => $n]; }, $l)]; } };
    $add('primary', 'warn', $names(function ($t) use ($st) { return empty($st[$t['name']]['primary']); }));
    $add('myisam', 'warn', $names(function ($t) { return strcasecmp((string) $t['engine'], 'MyISAM') === 0; }));
    $add('utf8', 'warn', $names(function ($t) { return (bool) preg_match('~^utf8(mb3)?_~', (string) $t['coll']); }));
    // An index is not needed when another one starts with the same columns
    $twice = [];
    foreach ($tables as $t => $x) {
        $ix = isset($st[$t]) ? $st[$t]['indexes'] : [];
        foreach ($ix as $a => $da) {
            if (strpos($da, 'INDEX (') !== 0) { continue; }
            foreach ($ix as $b => $dbx) {
                if ($a === $b || !preg_match('~^(PRIMARY|UNIQUE|INDEX) \((.*)\)$~', $dbx, $y)) { continue; }
                $x1 = substr($da, 7, -1);
                if ($y[2] === $x1 ? ($y[1] !== 'INDEX' || strcmp($a, $b) > 0) : strpos($y[2], "$x1, ") === 0) { $twice[] = "$t.$a ($x1), $b ($y[2])"; break; }
            }
        }
    }
    $add('indexes', 'info', $twice);
    usort($list, function ($a, $b) { return ($a['level'] === 'warn' ? 0 : 1) - ($b['level'] === 'warn' ? 0 : 1); });
    return ['list' => $list, 'skipped' => array_values(array_unique($skipped)), 'tables' => count($tables)];
}
