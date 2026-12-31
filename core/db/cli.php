<?php
// The "dev db" commands. Usage: php cli.php <command> [arguments] [--json]
ini_set('display_errors', 'stderr');
require __DIR__ . '/lib.php';

$args = array_slice($argv, 1);
$json = in_array('--json', $args, true);
$args = array_values(array_diff($args, ['--json']));
$cmd = isset($args[0]) ? $args[0] : '';
$arg = function ($i) use ($args) { return isset($args[$i]) && $args[$i] !== '' ? $args[$i] : null; };

function size($n) { return $n >= 1073741824 ? sprintf('%.1f GB', $n / 1073741824) : ($n >= 1048576 ? sprintf('%.1f MB', $n / 1048576) : ceil($n / 1024) . ' KB'); }
function num($n, $exact = true) { return $n === null ? '-' : ($exact ? '' : '~') . number_format($n); }
function ms($s) { return $s >= 1 ? sprintf('%.2f s', $s) : sprintf('%.1f ms', $s * 1000); }
function width($s) { return function_exists('mb_strwidth') ? mb_strwidth($s, 'UTF-8') : strlen($s); }
// Columns with a name starting with ">" are aligned to the right
function grid($head, $rows) {
    $right = array_map(function ($h) { return strpos($h, '>') === 0; }, $head);
    $head = array_map(function ($h) { return ltrim($h, '>'); }, $head);
    $w = array_map('width', $head);
    $rows = array_map('array_values', $rows);
    foreach ($rows as $r) { foreach ($r as $i => $v) { $w[$i] = max($w[$i], width((string) $v)); } }
    foreach (array_merge([$head, array_map(function ($n) { return str_repeat('-', $n); }, $w)], $rows) as $r) {
        $line = '  ';
        foreach ($r as $i => $v) { $pad = str_repeat(' ', $w[$i] - width((string) $v)); $line .= ($right[$i] ? $pad . $v : $v . $pad) . '  '; }
        echo rtrim($line) . "\n";
    }
}
function out($data) { echo json_encode($data, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE) . "\n"; }

try {
    if ($cmd === 'list') {
        $l = databases();
        if ($json) { out($l); exit; }
        if (!$l) { echo "No databases yet.\n"; exit; }
        grid(['Database', '>Tables', '>Size', 'Used by'], array_map(function ($d) { return [$d['name'], $d['tables'], size($d['size']), $d['sites'] ? implode(', ', $d['sites']) : '(no site)']; }, $l));
    } elseif ($cmd === 'tables') {
        $db = need_db($arg(1));
        $l = tables($db, 10.0, 60.0);
        if ($json) { out($l); exit; }
        echo "$db: " . count($l) . ' tables, ' . size(array_sum(array_map(function ($t) { return $t['data'] + $t['index']; }, $l))) . "\n";
        if ($l) { grid(['Table', '>Rows', '>Data', '>Indexes', 'Engine'], array_map(function ($t) { return [$t['name'], $t['view'] ? 'view' : num($t['rows'], $t['exact']), size($t['data']), size($t['index']), (string) $t['engine']]; }, $l)); }
    } elseif ($cmd === 'mark') {
        $db = need_db($arg(1));
        $s = mark($db);
        if ($json) { out(['db' => $db, 'time' => $s['time'], 'tables' => count($s['tables'])]); exit; }
        echo "Marked $db: " . count($s['tables']) . " tables. After your changes, run: dev db diff $db\n";
    } elseif ($cmd === 'diff') {
        $db = need_db($arg(1));
        $d = diff($db);
        if ($d === null) { throw new RuntimeException("There is no mark for $db yet. Run this before your changes: dev db mark $db"); }
        if ($json) { out(['db' => $db] + $d); exit; }
        echo "$db, compared with the mark of " . gmdate('Y-m-d H:i:s', $d['since'] + 60 * (int) getenv('INITDEV_UTC_OFFSET')) . "\n";
        if (!$d['tables']) { echo "  No changes.\n"; }
        $sign = ['added' => '+', 'removed' => '-', 'changed' => '~'];
        foreach ($d['tables'] as $name => $t) {
            $what = $t['view'] ? 'view' : 'table';
            if ($t['state'] === 'added') { echo "+ $what $name  ($t[columns] columns" . ($t['view'] ? '' : ', ' . num($t['rows'], $t['exact']) . ' rows') . ")\n"; continue; }
            if ($t['state'] === 'removed') { echo "- $what $name" . ($t['view'] ? '' : '  (had ' . num($t['rows'], $t['exact']) . ' rows)') . "\n"; continue; }
            echo "~ $what $name\n";
            foreach ($t['items'] as $i) {
                if ($i['what'] === 'rows') { $n = $i['to'] - $i['from']; echo '    ~ rows ' . num($i['from']) . ' -> ' . num($i['to']) . '  (' . ($n > 0 ? '+' : '') . number_format($n) . ")\n"; }
                elseif ($i['what'] === 'values') { echo "    ~ values changed, same number of rows\n"; }
                else {
                    echo '    ' . $sign[$i['change']] . rtrim(" $i[what] $i[name]") . '  ';
                    echo $i['change'] === 'changed' ? "$i[from]  ->  $i[to]\n" : (isset($i['to']) ? $i['to'] : $i['from']) . "\n";
                }
            }
        }
    } elseif ($cmd === 'check') {
        $db = need_db($arg(1));
        $c = check($db);
        if ($json) { out(['db' => $db] + $c); exit; }
        $say = [
            'autoload' => function ($x) { return "$x[count] options are loaded on every request, " . size($x['size']) . " in $x[table]" . ($x['level'] === 'warn' ? '. WordPress advises less than 800 KB' : '') . '. Largest:'; },
            'transients' => function ($x) { return number_format($x['count']) . " expired " . ($x['count'] === 1 ? 'transient' : 'transients') . " in $x[table]. Delete them in the site folder with: wp transient delete --expired"; },
            'orphans' => function ($x) { return number_format($x['count']) . ($x['count'] === 1 ? ' row' : ' rows') . " in $x[table] without an entry in $x[owner]"; },
            'primary' => function () { return 'Tables without a primary key:'; },
            'myisam' => function () { return 'MyISAM tables, which lock as a whole and have no transactions:'; },
            'utf8' => function () { return 'Tables in the old utf8 (3 bytes), which cannot store emoji:'; },
            'indexes' => function () { return 'Indexes that another index already covers:'; },
        ];
        echo "$db: $c[tables] tables checked\n";
        if (!$c['list']) { echo "  Nothing to report.\n"; }
        foreach ($c['list'] as $x) {
            echo ($x['level'] === 'warn' ? '! ' : '- ') . $say[$x['id']]($x) . "\n";
            foreach (isset($x['items']) ? $x['items'] : [] as $i) { echo '    ' . $i['name'] . (isset($i['size']) ? '  ' . size($i['size']) : '') . "\n"; }
        }
        if ($c['skipped']) { echo 'Took too long and was skipped: ' . implode(', ', $c['skipped']) . "\n"; }
    } elseif ($cmd === 'slow') {
        $a = $arg(1);
        if ($a === 'on') {
            $s = $arg(2) === null ? 0.1 : $arg(2);
            if (!is_numeric($s) || $s < 0) { throw new RuntimeException('The limit is a number of seconds, for example: dev db slow on 0.5'); }
            slow_on($s);
            echo $s == 0 ? "Recording every query. Turn it off when you are done: dev db slow off\n" : "Recording queries that take $s s or longer. See them with: dev db slow\n";
            exit;
        }
        if ($a === 'off') { slow_off(); echo "Recording is off. What was recorded stays until: dev db slow clear\n"; exit; }
        if ($a === 'clear') { slow_clear(); echo "Cleared.\n"; exit; }
        $st = slow_state();
        $l = slow_list($a === null ? null : need_db($a));
        if ($json) { out($st + $l); exit; }
        echo $st['on'] ? 'Recording is ON' . ($st['seconds'] > 0 ? " for queries that take $st[seconds] s or longer" : ' for every query') . "\n" : "Recording is OFF. Turn it on with: dev db slow on\n";
        if (!$l['list']) { echo "  Nothing recorded.\n"; }
        foreach (array_slice($l['list'], 0, 20) as $q) {
            echo "\n$q[db]  " . number_format($q['count']) . 'x  total ' . ms($q['total']) . '  slowest ' . ms($q['max']) . '  examined ' . number_format($q['examined']) . ' rows, returned ' . number_format($q['sent']) . "\n";
            echo '  ' . (strlen($q['query']) > 600 ? mb_strcut($q['query'], 0, 600, 'UTF-8') . ' ...' : $q['query']) . "\n";
        }
        if (count($l['list']) > 20) { echo "\n" . (count($l['list']) - 20) . " more on http://db.test\n"; }
    } elseif ($cmd === 'query') {
        // Typed by the user in PowerShell, so it runs with full rights
        $db = need_db($arg(1));
        $sql = preg_replace('/^\xEF\xBB\xBF/', '', (string) file_get_contents($args[2]));
        $m = connect('root', $db);
        $m->multi_query($sql);
        $all = [];
        do {
            $r = $m->store_result();
            if ($r) {
                $head = array_map(function ($f) { return $f->name; }, $r->fetch_fields());
                $data = $r->fetch_all($json ? MYSQLI_ASSOC : MYSQLI_NUM);
                if ($json) { $all[] = $data; continue; }
                if ($data) { grid(array_map(function ($h) { return ltrim($h, '>'); }, $head), array_map(function ($x) { return array_map(function ($v) { return $v === null ? 'NULL' : str_replace(["\r", "\n", "\t"], ['', '\n', '\t'], preg_match('//u', $v) ? $v : '0x' . bin2hex($v)); }, $x); }, $data)); }
                echo '(' . number_format(count($data)) . (count($data) === 1 ? ' row' : ' rows') . ")\n";
            } elseif ($json) { $all[] = ['affected' => $m->affected_rows]; }
            else { echo 'OK, ' . number_format(max(0, $m->affected_rows)) . " rows affected\n"; }
        } while ($m->more_results() && $m->next_result());
        if ($json) { out(count($all) === 1 ? $all[0] : $all); }
    } else { throw new RuntimeException('Unknown command'); }
} catch (Throwable $e) {
    // dev shows this line in red
    echo 'ERROR: ' . $e->getMessage() . "\n";
    exit(1);
}
