<?php
// The InitDev database page, at http://db.test and http://localhost/db/, on this computer only.
// It shows databases and changes nothing in them. SQL typed here runs as an account that can only read.

ini_set('display_errors', '0');
ini_set('zlib.output_compression', '0');
set_time_limit(120);
require __DIR__ . '/lib.php';
require dirname(__DIR__) . '/ui/page.php';

function done($code, $type = 'text/plain; charset=utf-8', $body = '') {
    http_response_code($code);
    header("Content-Type: $type");
    echo $body;
    exit;
}
function json($data, $code = 200) { done($code, 'application/json', json_encode($data, JSON_INVALID_UTF8_SUBSTITUTE | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE)); }
function input($k) { return isset($_POST[$k]) && is_string($_POST[$k]) ? $_POST[$k] : null; }

// Text the browser can show. Long values are cut, binary ones become hex. Returns null, text, or [text, full length, binary]
function cell($v, $max = 300) {
    if ($v === null) { return null; }
    $v = (string) $v;
    $n = strlen($v);
    if (!preg_match('//u', $v) || strpos($v, "\0") !== false) { return ['0x' . bin2hex(substr($v, 0, 32)) . ($n > 32 ? '...' : ''), $n, true]; }
    if ($n <= $max) { return $v; }
    // Do not cut inside a character
    return [preg_match('/^.{0,' . $max . '}/us', $v, $m) ? $m[0] : '', $n, false];
}
function result($r, $limit, $max = 300) {
    $cols = array_map(function ($f) { return $f->name; }, $r->fetch_fields());
    $out = [];
    $more = false;
    while ($x = $r->fetch_row()) {
        if (count($out) === $limit) { $more = true; break; }
        $out[] = array_map(function ($v) use ($max) { return cell($v, $max); }, $x);
    }
    return ['columns' => $cols, 'rows' => $out, 'more' => $more];
}

const CSV_ROWS = 100000;
// Sends all rows as CSV that Excel opens with the right characters
function csv($r) {
    if (!$r instanceof mysqli_result) { done(400); }
    header('Content-Type: text/csv; charset=utf-8');
    echo "\xEF\xBB\xBF";
    $out = fopen('php://output', 'w');
    fputcsv($out, array_map(function ($f) { return $f->name; }, $r->fetch_fields()), ',', '"', '');
    for ($n = 0; $n < CSV_ROWS && ($x = $r->fetch_row()); $n++) {
        fputcsv($out, array_map(function ($v) { return $v !== null && !preg_match('//u', $v) ? '0x' . bin2hex($v) : $v; }, $x), ',', '"', '');
    }
    exit;
}

// Only these names: otherwise a website could point its own domain at 127.0.0.1 and read the databases
$host = strtolower(preg_replace('/:\d+$/', '', isset($_SERVER['HTTP_HOST']) ? $_SERVER['HTTP_HOST'] : ''));
if (!in_array($host, ['db.test', 'localhost', '127.0.0.1'], true)) { done(403, 'text/plain; charset=utf-8', 'Open http://localhost/db/ instead.'); }
header('X-Content-Type-Options: nosniff');
header('Referrer-Policy: no-referrer');
header('Cache-Control: no-store');

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    // Other websites cannot add this header, so they cannot ask for anything here
    if (empty($_SERVER['HTTP_X_INITDEV'])) { done(403); }
    try {
        $do = input('do');
        if ($do === 'home') { json(['databases' => databases(), 'slow' => slow_state()]); }
        if ($do === 'slow') { json(['slow' => slow_state()] + slow_list(input('db') === null || input('db') === '' ? null : need_db(input('db')))); }
        if ($do === 'slow-on') { slow_on(input('seconds')); json(['slow' => slow_state()]); }
        if ($do === 'slow-off') { slow_off(); json(['slow' => slow_state()]); }
        if ($do === 'slow-clear') { slow_clear(); json(['ok' => true]); }

        $db = need_db(input('db'));
        if ($do === 'tables') { json(['tables' => tables($db)]); }
        if ($do === 'mark') { $s = mark($db); json(['time' => $s['time'], 'tables' => count($s['tables'])]); }
        if ($do === 'check') { json(['check' => check($db)]); }
        if ($do === 'diff') { json(['diff' => diff($db)]); }
        if ($do === 'query') {
            if (!read_only_sql((string) input('sql'))) { json(['error' => '', 'kind' => 'readonly'], 422); }
            $m = reader($db);
            $m->query('SET SESSION max_statement_time = 15');
            $m->query('START TRANSACTION READ ONLY');
            if (input('csv')) { csv($m->query((string) input('sql'), MYSQLI_USE_RESULT)); }
            $t = microtime(true);
            $r = $m->query((string) input('sql'));
            $sec = microtime(true) - $t;
            json($r instanceof mysqli_result ? result($r, 500) + ['seconds' => $sec] : ['columns' => [], 'rows' => [], 'more' => false, 'seconds' => $sec]);
        }

        $table = (string) input('table');
        $st = structure($db, $table);
        if (!isset($st[$table])) { throw new RuntimeException("There is no table named '$table'."); }
        $st = $st[$table];
        if ($do === 'structure') {
            $m = reader($db);
            $sql = $m->query('SHOW CREATE TABLE ' . qi($table))->fetch_row();
            json(['columns' => $st['columns'], 'indexes' => (object) $st['indexes'], 'keys' => (object) $st['keys'], 'sql' => $sql[1]]);
        }
        if ($do === 'rows') {
            $m = reader($db);
            $m->query('SET SESSION max_statement_time = 15');
            $has = function ($c) use ($st) { return $c !== null && isset($st['columns'][$c]); };
            $where = '';
            $args = [];
            $find = input('find');
            if ($find !== null && $find !== '') {
                $cols = $has(input('in')) ? [input('in')] : array_keys($st['columns']);
                $like = '%' . addcslashes($find, '%_\\') . '%';
                $where = ' WHERE ' . implode(' OR ', array_map(function ($c) { return 'CONVERT(' . qi($c) . ' USING utf8mb4) LIKE ?'; }, $cols));
                $args = array_fill(0, count($cols), $like);
            }
            // Newest first, so that what was just added is on top
            $dir = input('dir') === 'asc' ? 'ASC' : 'DESC';
            $by = $has(input('sort')) ? [input('sort')] : $st['primary'];
            $order = $by ? ' ORDER BY ' . implode(', ', array_map(function ($c) use ($dir) { return qi($c) . " $dir"; }, $by)) : '';
            $page = max(0, (int) input('page'));
            $csv = (bool) input('csv');
            if ($csv) { $m->query('SET SESSION max_statement_time = 60'); }
            $s = $m->prepare('SELECT * FROM ' . qi($table) . "$where$order LIMIT " . ($csv ? CSV_ROWS : '51 OFFSET ' . $page * 50));
            if ($args) { $s->bind_param(str_repeat('s', count($args)), ...$args); }
            $s->execute();
            if ($csv) { csv($s->get_result()); }
            json(result($s->get_result(), 50) + ['primary' => $st['primary'], 'sort' => count($by) === 1 ? $by[0] : null, 'dir' => strtolower($dir)]);
        }
        if ($do === 'row') {
            // One row with its long values, found by its primary key
            $key = json_decode((string) input('key'), true);
            if (!$st['primary'] || !is_array($key) || count($key) !== count($st['primary'])) { done(400); }
            $s = reader($db)->prepare('SELECT * FROM ' . qi($table) . ' WHERE ' . implode(' AND ', array_map(function ($c) { return qi($c) . ' = ?'; }, $st['primary'])));
            $v = array_map('strval', array_values($key));
            $s->bind_param(str_repeat('s', count($v)), ...$v);
            $s->execute();
            json(result($s->get_result(), 1, 5000));
        }
        if ($do === 'value') {
            // One complete value, found by its primary key
            $key = json_decode((string) input('key'), true);
            $col = input('column');
            if (!$st['primary'] || !is_array($key) || !isset($st['columns'][$col])) { done(400); }
            $m = reader($db);
            $s = $m->prepare('SELECT ' . qi($col) . ' FROM ' . qi($table) . ' WHERE ' . implode(' AND ', array_map(function ($c) { return qi($c) . ' = ?'; }, $st['primary'])));
            $v = array_map('strval', array_values($key));
            if (count($v) !== count($st['primary'])) { done(400); }
            $s->bind_param(str_repeat('s', count($v)), ...$v);
            $s->execute();
            $x = $s->get_result()->fetch_row();
            json(['value' => $x ? cell($x[0], 200000) : null]);
        }
        done(400);
    } catch (mysqli_sql_exception $e) {
        $c = $e->getCode();
        json(['error' => $e->getMessage(), 'kind' => in_array($c, [2002, 2003, 2006, 2013], true) ? 'off' : (in_array($c, [1142, 1143, 1227, 1290, 1044, 1370, 1792, 1045], true) ? 'readonly' : ($c === 1969 ? 'timeout' : 'sql'))], 422);
    } catch (Throwable $e) { json(['error' => $e->getMessage(), 'kind' => 'other'], 422); }
}

if (isset($_GET['icon'])) {
    header('Cache-Control: max-age=3600');
    done(200, 'image/svg+xml', file_get_contents(dirname(__DIR__) . '/mail/' . ($_GET['icon'] === 'tab' ? 'favicon.svg' : 'logo.svg')));
}
send_page(__DIR__ . '/page.html');
