<?php
// The "dev logs" command. Usage: php cli.php show|clear [name] [--level=] [--since=] [--find=] [--limit=] [--json]
ini_set('display_errors', 'stderr');
require __DIR__ . '/lib.php';

$o = [];
$pos = [];
foreach (array_slice($argv, 1) as $a) { if (preg_match('~^--([a-z]+)(?:=(.*))?$~s', $a, $m)) { $o[$m[1]] = isset($m[2]) ? $m[2] : true; } else { $pos[] = $a; } }
$name = isset($pos[1]) ? preg_replace('~\.test$~i', '', $pos[1]) : null;
utc_offset((int) getenv('INITDEV_UTC_OFFSET'));
function size($n) { return $n >= 1048576 ? sprintf('%.1f MB', $n / 1048576) : ceil($n / 1024) . ' KB'; }

try {
    $services = service_files(true);
    $site = $name === null ? null : find_site($name);
    if ($name === 'php') { $src = array_values(array_filter(array_keys($services), function ($s) { return strpos($s, 'php-') === 0; })); }
    elseif ($name !== null && !$site) {
        $src = [strtolower($name)];
        if (!isset($services[$src[0]])) {
            if (preg_match('~^php-\d+\.\d+$~', $src[0])) { echo "PHP has not logged anything there yet.\n"; exit; }
            throw new RuntimeException("There is no site or log named '$name'. Logs: " . implode(', ', array_keys($services)) . '. Sites: ' . (implode(', ', array_map(function ($s) { return $s['name']; }, sites())) ?: '(none)'));
        }
    }

    if ($pos[0] === 'clear') {
        $sum = 0;
        $busy = [];
        $failed = [];
        foreach ($name === null ? [null] : ($site ? [$site['name']] : $src) as $t) { $r = clear_logs($t); $sum += $r['freed']; $busy = array_merge($busy, $r['busy']); $failed = array_merge($failed, $r['failed']); }
        echo ($failed || $busy ? 'Done' : ($name === null ? 'All logs were cleared' : "The log of $name was cleared")) . ', ' . size($sum) . " freed.\n";
        foreach ($failed as $f) { echo "  Could not change the log of $f. Another program may have it open.\n"; }
        foreach ($busy as $b) { echo "  $b is running, so its own output was kept. It starts again with the app.\n"; }
        exit;
    }

    $since = null;
    if (isset($o['since'])) {
        if (!preg_match('~^(\d+)([smhd])$~', (string) $o['since'], $m)) { throw new RuntimeException('--since looks like 10m, 2h or 1d'); }
        $since = time() - $m[1] * ['s' => 1, 'm' => 60, 'h' => 3600, 'd' => 86400][$m[2]];
    }
    // --level=warning means warnings and everything worse
    $worst = null;
    if (isset($o['level'])) {
        $worst = array_search(strtolower((string) $o['level']), LOG_LEVELS, true);
        if ($worst === false) { throw new RuntimeException('--level is one of: ' . implode(', ', LOG_LEVELS)); }
        // Notices and deprecated code belong together
        if ($worst === 3) { $worst = 4; }
    }
    $limit = isset($o['limit']) ? max(1, (int) $o['limit']) : 20;
    $d = logs($since, $name === null ? null : ($site ? function ($s, $n) use ($site) { return $n === $site['name']; } : function ($s, $n) use ($src) { return in_array($s, $src, true); }), $name !== null);
    $quiet = 0;
    $list = array_values(array_filter($d['list'], function ($g) use ($name, $worst, $o, &$quiet) {
        $l = array_search($g['level'], LOG_LEVELS, true);
        if ($worst !== null && $l > $worst) { return false; }
        if (isset($o['find']) && stripos("$g[title]\n$g[file]\n$g[trace]", (string) $o['find']) === false) { return false; }
        // Without a name: what services say while they work is not a problem
        if ($name === null && $worst === null && $g['site'] === null && $g['level'] === 'info' && strpos($g['src'], 'php-') !== 0) { $quiet++; return false; }
        return true;
    }));
    $total = count($list);
    $list = array_slice($list, 0, $limit);
    $at = function ($t) { return gmdate('Y-m-d H:i:s', $t + utc_offset()); };

    if (isset($o['json'])) {
        echo json_encode(['total' => $total, 'entries' => array_map(function ($g) use ($at) {
            return ['level' => $g['level'], 'message' => $g['title'], 'file' => $g['file'], 'line' => $g['line'], 'site' => $g['site'], 'source' => $g['src'], 'count' => $g['count'], 'first' => $at($g['first']), 'last' => $at($g['last']), 'details' => $g['trace']];
        }, $list)], JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE) . "\n";
        exit;
    }
    if (!$list) {
        echo 'Nothing' . ($d['list'] && $total === 0 && (isset($o['level']) || isset($o['find'])) ? ' matches' : ' logged') . ($name === null ? '' : " for $name") . (isset($o['since']) ? " in the last $o[since]" : '') . ".\n";
        if ($quiet) { echo "Messages of the services themselves: dev logs initdev | nginx | mariadb | redis\n"; }
        exit;
    }
    echo ($total > $limit ? "The newest $limit of $total messages" : ($total === 1 ? '1 message' : "$total messages")) . ", newest first\n";
    foreach ($list as $g) {
        $today = substr($at(time()), 0, 10);
        $t = $at($g['last']);
        // dev colors lines that start with a level
        echo "\n" . str_pad(strtoupper($g['level']), 10) . '  ' . (strpos($t, $today) === 0 ? substr($t, 11) : $t) . ($g['count'] > 1 ? '  ' . number_format($g['count']) . 'x' : '') . '  ' . ($g['site'] !== null ? "$g[site]  " : '') . $g['label'] . ($g['part'] ? "  {$g['part'][0]} {$g['part'][1]}" : '') . "\n";
        echo '  ' . str_replace("\n", "\n  ", $g['title']) . "\n";
        if ($g['file'] !== null) { echo "  $g[short]:$g[line]\n"; }
        $x = $g['trace'] === '' ? [] : explode("\n", $g['trace']);
        foreach (array_slice($x, 0, 8) as $l) { echo '    ' . rtrim($l) . "\n"; }
        if (count($x) > 8) { echo '    ... ' . (count($x) - 8) . " more lines\n"; }
    }
    if ($d['cut']) { echo "\nOnly the last 1 MB of large logs is read. To empty them: dev logs clear\n"; }
} catch (Throwable $e) {
    // dev shows this line in red
    echo 'ERROR: ' . $e->getMessage() . "\n";
    exit(1);
}
