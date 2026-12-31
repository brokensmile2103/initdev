<?php
// Reads the logs of InitDev and of every site. Shared by "dev logs" (cli.php) and the page at http://log.test (index.php).
// Nothing is collected or copied: the files are read only when someone asks, and only their last part.

const LOG_TAIL = 1048576;      // bytes read at the end of each file
const LOG_LEVELS = ['fatal', 'error', 'warning', 'notice', 'deprecated', 'info'];
ini_set('memory_limit', '-1');

function root_dir() { return dirname(__DIR__, 2); }
function slashes($p) { return str_replace('\\', '/', $p); }
function utc_offset($minutes = null) {
    static $m = 0;
    if ($minutes !== null) { $m = max(-900, min(900, (int) $minutes)); }
    return $m * 60;
}

// ---------------------------------------------------------------- files

// name, type and dir of every site. "dev" writes run/sites.json.
function sites() {
    static $l = null;
    if ($l !== null) { return $l; }
    $d = json_decode((string) @file_get_contents(root_dir() . '/run/sites.json'), true);
    $l = [];
    foreach (is_array($d) ? $d : [] as $s) { if (isset($s['name'], $s['dir'], $s['type'])) { $s['dir'] = rtrim(slashes($s['dir']), '/'); $l[] = $s; } }
    return $l;
}
// WordPress can keep its log elsewhere: define('WP_DEBUG_LOG', 'D:/logs/shop.log')
function wp_log($dir) {
    $t = (string) @file_get_contents("$dir/wp-config.php");
    if (preg_match('~^\s*define\(\s*[\'"]WP_DEBUG_LOG[\'"]\s*,\s*([\'"])([^\'"]+\.(?:log|txt))\1\s*\)~mi', $t, $m)) { return slashes(str_replace('\\\\', '\\', $m[2])); }
    return "$dir/wp-content/debug.log";
}
function laravel_zone($dir) {
    if (preg_match('~^\s*APP_TIMEZONE\s*=\s*["\']?([\w/+-]+)~m', (string) @file_get_contents("$dir/.env"), $m)) { return $m[1]; }
    if (preg_match('~^\s*[\'"]timezone[\'"]\s*=>\s*(?:env\([^,]+,\s*)?[\'"]([\w/+-]+)[\'"]~m', (string) @file_get_contents("$dir/config/app.php"), $m)) { return $m[1]; }
    return 'UTC';
}
// Every log file: path, format, source and, when the whole file belongs to one, the site
function log_files($old = false) {
    $out = [];
    $add = function ($file, $kind, $src, $label, $site = null, $zone = null) use (&$out) {
        if (is_file($file)) { $out[] = ['file' => $file, 'kind' => $kind, 'src' => $src, 'label' => $label, 'site' => $site, 'zone' => $zone]; }
    };
    foreach (sites() as $s) {
        if ($s['type'] === 'wordpress') { $add(wp_log($s['dir']), 'php', 'wordpress', 'WordPress', $s['name']); }
        if ($s['type'] === 'laravel') {
            $l = glob(addcslashes($s['dir'], '[]*?{}') . '/storage/logs/laravel*.log') ?: [];
            usort($l, function ($a, $b) { return filemtime($b) - filemtime($a); });
            foreach (array_slice($l, 0, 3) as $f) { $add($f, 'laravel', 'laravel', 'Laravel', $s['name'], laravel_zone($s['dir'])); }
        }
        if ($s['type'] === 'node' || $s['type'] === 'app') { $add(root_dir() . "/logs/app-$s[name].log", 'app', 'app', 'App', $s['name']); }
    }
    foreach (service_files($old) as $id => $label) { $add(root_dir() . "/logs/$id.log", strpos($id, 'php-') === 0 ? 'php' : $id, $id, $label); }
    return $out;
}
// PHP versions in use come from run/info.json. Logs of versions that no site uses any more are left out, unless $old.
function service_files($old = false) {
    $out = [];
    $i = json_decode((string) @file_get_contents(root_dir() . '/run/info.json'), true);
    $used = isset($i['usedPhp']) && is_array($i['usedPhp']) ? $i['usedPhp'] : [];
    if ($used && !$old) {
        natsort($used);
        foreach (array_reverse($used) as $v) { $out["php-$v"] = "PHP $v"; }
        return $out + ['nginx' => 'Nginx', 'mariadb' => 'MariaDB', 'redis' => 'Redis', 'initdev' => 'InitDev'];
    }
    $l = glob(addcslashes(root_dir(), '[]*?{}') . '/logs/php-*.log') ?: [];
    natsort($l);
    foreach (array_reverse($l) as $f) { $id = basename($f, '.log'); if (preg_match('~^php-\d+\.\d+$~', $id)) { $out[$id] = 'PHP ' . substr($id, 4); } }
    return $out + ['nginx' => 'Nginx', 'mariadb' => 'MariaDB', 'redis' => 'Redis', 'initdev' => 'InitDev'];
}
// Changes when any log changes, without reading them
function log_state() {
    $s = '';
    foreach (log_files() as $f) { $s .= $f['file'] . '|' . @filesize($f['file']) . '|' . @filemtime($f['file']) . "\n"; }
    return md5($s);
}

// ---------------------------------------------------------------- reading

function read_tail($file, $max, &$cut) {
    $cut = false;
    $h = @fopen($file, 'rb');
    if (!$h) { return ''; }
    $n = (int) fstat($h)['size'];
    if ($max && $n > $max) { $cut = true; fseek($h, -$max, SEEK_END); fgets($h); }
    $t = (string) stream_get_contents($h);
    fclose($h);
    return $t;
}
// The first line of an entry, for each format. Other lines belong to the entry above them.
function start_of($kind) {
    $r = [
        'php' => '~^\[(\d\d-[A-Z][a-z]{2}-\d{4} \d\d:\d\d:\d\d)(?: ([^\]]+))?\] ?(.*)$~s',
        'laravel' => '~^\[(\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d)[^\]]*\] ([\w.-]+)\.([A-Z]+): (.*)$~s',
        'nginx' => '~^(\d{4}/\d\d/\d\d \d\d:\d\d:\d\d) \[(\w+)\] \d+#\d+: (?:\*\d+ )?(.*)$~s',
        'mariadb' => '~^(\d{4}-\d\d-\d\d +\d{1,2}:\d\d:\d\d) \d+ \[(\w+)\] (.*)$~s',
        'redis' => '~^(?:\[\d+\]|\d+:\w) (\d\d [A-Z][a-z]{2}(?: \d{4})? \d\d:\d\d:\d\d)(?:\.\d+)? ([.*#-]) (.*)$~s',
        'initdev' => '~^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)  (.*)$~s',
    ];
    return $r[$kind];
}
// Splits a log into entries: arrays of lines, oldest first
function split_log($kind, $text) {
    $out = [];
    $n = -1;
    $rx = $kind === 'app' ? '~^(?=\S)(?![})\]])~' : start_of($kind);
    foreach (explode("\n", $text) as $line) {
        $line = rtrim($line, "\r");
        $new = preg_match($rx, $line);
        // Xdebug writes each line of a stack trace with a date of its own
        if ($new && $kind === 'php' && $n >= 0 && preg_match('~^\[[^\]]+\] PHP (?:Stack trace:|\s*\d+\. )~', $line)) { $new = false; }
        if ($new) { $out[++$n] = [$line]; } elseif ($n >= 0) { $out[$n][] = $line; }
    }
    return $out;
}
function when($text, $zone = null) {
    static $zones = [];
    if ($zone === null) { $t = strtotime("$text UTC"); return $t === false ? null : $t - utc_offset(); }
    if (!isset($zones[$zone])) { try { $zones[$zone] = new DateTimeZone($zone); } catch (Exception $e) { $zones[$zone] = new DateTimeZone('UTC'); } }
    $d = date_create($text, $zones[$zone]);
    return $d ? $d->getTimestamp() : null;
}
function plain($s) { return trim(html_entity_decode(preg_replace('~</?[a-z][^<>]*>~i', '', $s), ENT_QUOTES, 'UTF-8')); }

// One entry -> time, level, title, file, line, trace
function parse_entry($f, $lines) {
    $e = ['time' => null, 'level' => 'info', 'title' => '', 'file' => null, 'line' => null, 'trace' => ''];
    $first = $lines[0];
    $rest = rtrim(implode("\n", array_slice($lines, 1)));
    $kind = $f['kind'];
    if ($kind === 'app') {
        $clean = function ($s) { return preg_replace('~\x1b\[[0-9;?]*[A-Za-z]~', '', $s); };
        $e['title'] = trim($clean($first));
        $e['trace'] = $clean($rest);
        if (preg_match('~\b(?:\w*error|exception|traceback|fatal|unhandled)\b~i', $e['title'])) { $e['level'] = 'error'; }
        elseif (preg_match('~\bwarn(?:ing)?\b~i', $e['title'])) { $e['level'] = 'warning'; }
        elseif (preg_match('~\bdeprecat~i', $e['title'])) { $e['level'] = 'deprecated'; }
        return $e;
    }
    preg_match(start_of($kind), $first, $m);
    if ($kind === 'php') {
        $e['time'] = when($m[1], isset($m[2]) && $m[2] !== '' ? $m[2] : 'UTC');
        $msg = $m[3];
        if (preg_match('~^PHP (Fatal error|Parse error|Core error|Compile error|Recoverable fatal error|Warning|Core warning|Compile warning|Notice|Strict Standards|Deprecated): +(.*)$~s', $msg, $p)) {
            $map = ['Warning' => 'warning', 'Core warning' => 'warning', 'Compile warning' => 'warning', 'Notice' => 'notice', 'Strict Standards' => 'notice', 'Deprecated' => 'deprecated'];
            $e['level'] = isset($map[$p[1]]) ? $map[$p[1]] : 'fatal';
            $msg = $p[2];
            // "... in shop.php on line 12", or "... in shop.php:12" followed by a stack trace
            $all = $msg . ($rest === '' ? '' : "\n$rest");
            if (preg_match('~^(.*?) in ((?:[A-Za-z]:|/|\\\\)(?:(?! in | on line )[^\n])*?)(?::(\d+)| on line (\d+))\s*(?:\n(.*))?$~s', $all, $p)) {
                $msg = $p[1];
                $e['file'] = $p[2];
                $e['line'] = (int) ($p[3] !== '' ? $p[3] : $p[4]);
                $rest = isset($p[5]) ? $p[5] : '';
            }
            $rest = preg_replace('~\n?  thrown in [^\n]+ on line \d+\s*$~', '', $rest);
            $rest = preg_replace('~^\[[^\]\n]+\] PHP ~m', '', $rest);
            $rest = preg_replace('~^Stack trace:\n?~', '', ltrim($rest, "\n"));
            // An exception message may have several lines
            $k = explode("\n", $msg, 2);
            $e['title'] = plain($k[0]);
            if (isset($k[1])) { $rest = rtrim($k[1]) . "\n$rest"; }
        } else {
            if (strpos($msg, 'WordPress database error') === 0) {
                $e['level'] = 'error';
                // The query and the functions that led to it go below
                $all = $msg . ($rest === '' ? '' : "\n$rest");
                if (preg_match("~^(.*?) for query (.*?)(?: made by (.*))?$~s", $all, $p)) { $msg = $p[1]; $rest = trim($p[2]) . (isset($p[3]) ? "\n\n" . str_replace(', ', "\n", $p[3]) : ''); }
                if (preg_match("~ '([^'.]+)\.[^']+' ~", $msg, $p)) { $e['db'] = $p[1]; }
            }
            $e['title'] = $msg;
        }
        $e['trace'] = $rest;
    } elseif ($kind === 'laravel') {
        $e['time'] = when($m[1], $f['zone']);
        $map = ['EMERGENCY' => 'fatal', 'ALERT' => 'fatal', 'CRITICAL' => 'fatal', 'ERROR' => 'error', 'WARNING' => 'warning', 'NOTICE' => 'notice'];
        $e['level'] = isset($map[$m[3]]) ? $map[$m[3]] : 'info';
        $msg = $m[4];
        $i = strpos($msg, '{"exception":"[object]');
        if ($i === false) { $i = preg_match('~ \{"[^"]+":.*"exception":"\[object\]~', $msg, $p, PREG_OFFSET_CAPTURE) ? $p[0][1] + 1 : false; }
        if ($i !== false) {
            $x = substr($msg, $i);
            $msg = rtrim(substr($msg, 0, $i));
            if (preg_match('~ at ((?:[A-Za-z]:|/)[^\n]*?):(\d+)\)~', $x, $p)) { $e['file'] = stripslashes_path($p[1]); $e['line'] = (int) $p[2]; }
            $rest = preg_replace(['~^\[stacktrace\]\n?~', '~\n?"\}\s*$~'], '', $rest);
        }
        if ($e['level'] === 'deprecated' || $e['level'] === 'warning' && stripos($msg, 'deprecated') !== false) { $e['level'] = 'deprecated'; }
        $e['title'] = $msg;
        $e['trace'] = $rest;
    } elseif ($kind === 'nginx') {
        $e['time'] = when(str_replace('/', '-', $m[1]));
        $map = ['emerg' => 'fatal', 'alert' => 'error', 'crit' => 'error', 'error' => 'error', 'warn' => 'warning', 'notice' => 'notice'];
        $e['level'] = isset($map[$m[2]]) ? $map[$m[2]] : 'info';
        $msg = $m[3];
        if (preg_match('~^(.*?), client: [^,]+(?:, server: ([^,]*))?(.*)$~s', $msg, $p)) {
            $msg = $p[1];
            $e['host'] = strtolower(trim($p[2]));
            // The address that was asked for, one detail per line
            $rest = trim(preg_replace('~, (?=(?:request|subrequest|upstream|host|referrer): ")~', "\n", $p[3]) . "\n$rest");
        }
        $e['title'] = $msg;
        $e['trace'] = $rest;
    } elseif ($kind === 'mariadb') {
        $e['time'] = when(preg_replace('~ +~', ' ', $m[1]));
        $map = ['ERROR' => 'error', 'Warning' => 'warning'];
        // PHP and InitDev close connections without saying goodbye all the time
        $e['level'] = isset($map[$m[2]]) && strpos($m[3], 'Aborted connection') !== 0 ? $map[$m[2]] : 'info';
        $e['title'] = $m[3];
        $e['trace'] = $rest;
    } elseif ($kind === 'redis') {
        // Older versions of Redis leave the year out
        $e['time'] = when(preg_replace('~^(\d\d [A-Z][a-z]{2}) (?=\d\d:)~', '$1 ' . gmdate('Y', time() + utc_offset()) . ' ', $m[1]));
        // Redis marks its version and its start with # too
        if ($m[2] === '#' && preg_match('~warning|error|fail|fatal|can\'t|cannot|could not|unable|denied~i', $m[3])) { $e['level'] = 'warning'; }
        $e['title'] = $m[3];
        $e['trace'] = $rest;
    } else {
        $e['time'] = when($m[1]);
        // Names of sites may contain any of these words
        if (preg_match('~^Job .* (?:ended \(code (-?\d+)\)|page: dev .*)$~U', $m[2], $j)) { if (!empty($j[1])) { $e['level'] = 'warning'; } }
        elseif (preg_match('~could not|cannot|can\'t|fail|error|crash|unexpected|not start|exited|invalid~i', $m[2])) { $e['level'] = 'warning'; }
        $e['title'] = $m[2];
        $e['trace'] = $rest;
    }
    return $e;
}
function stripslashes_path($p) { return preg_replace('~\\\\\\\\~', '\\', $p); }

// The site an entry of a shared log belongs to: by host name for Nginx, by folder for PHP
function site_of($e) {
    static $by = null;
    if ($by === null) {
        $by = [];
        foreach (sites() as $s) { foreach (site_dirs($s) as $d) { $by[strtolower($d) . '/'] = $s['name']; } }
        uksort($by, function ($a, $b) { return strlen($b) - strlen($a); });
    }
    if (isset($e['host'])) {
        foreach (sites() as $s) { $h = strtolower($s['name']) . '.test'; if ($e['host'] === $h || substr($e['host'], -strlen($h) - 1) === ".$h") { return $s['name']; } }
        return null;
    }
    if (isset($e['db'])) { foreach (sites() as $s) { if (isset($s['db']) && strcasecmp($s['db'], $e['db']) === 0) { return $s['name']; } } }
    foreach ([$e['file'], $e['title'] . "\n" . $e['trace']] as $t) {
        $t = strtolower(slashes((string) $t));
        if ($t === '') { continue; }
        foreach ($by as $dir => $name) { if (strpos($t, $dir) !== false) { return $name; } }
    }
    return null;
}
// A folder can be a link, and PHP reports the files behind it
function site_dirs($s) { $r = realpath($s['dir']); return array_unique($r === false ? [$s['dir']] : [$s['dir'], slashes($r)]); }
function find_site($name) { foreach (sites() as $s) { if (strcasecmp($s['name'], (string) $name) === 0) { return $s; } } return null; }
// "plugin init-chapters" or "theme init-manga": whose code it was
function part_of($e) {
    foreach ([$e['file'], $e['trace']] as $t) {
        if (preg_match('~/wp-content/(plugins|mu-plugins|themes)/([^/\s():]+)~', slashes((string) $t), $m)) { return [$m[1] === 'themes' ? 'theme' : 'plugin', $m[2]]; }
    }
    return null;
}

// ---------------------------------------------------------------- results

// Every message once, with how often and when it was written. The newest is first.
// $only: function (source, site) that says which entries are wanted
function logs($since = null, $only = null, $old = false) {
    $out = [];
    $cut = [];
    $order = 0;
    foreach (log_files($old) as $f) {
        // Not touched since then: nothing in it can be newer
        $mtime = (int) @filemtime($f['file']);
        if ($since !== null && $mtime < $since) { continue; }
        if ($only && $f['site'] !== null && !$only($f['src'], $f['site'])) { continue; }
        $list = split_log($f['kind'], read_tail($f['file'], LOG_TAIL, $was));
        if ($was) { $cut[] = $f['file']; }
        foreach ($list as $lines) {
            $e = parse_entry($f, $lines);
            // Output of an app has no dates. Its last line is as old as the file.
            $dated = $e['time'] !== null;
            $time = $dated ? $e['time'] : $mtime;
            if (($since !== null && $time < $since) || $e['title'] . $e['trace'] === '') { continue; }
            $site = $f['site'] !== null ? $f['site'] : site_of($e);
            if ($only && !$only($f['src'], $site)) { continue; }
            // What people print themselves is grouped only when it is identical. In errors, numbers may differ.
            $same = $e['level'] === 'info' ? $e['title'] . "\n" . $e['trace'] : preg_replace('~0x[0-9a-f]+|\d+~i', '#', $e['title']);
            $k = md5(implode("\0", [$f['src'], (string) $site, $e['level'], $same, (string) $e['file'], (string) $e['line']]));
            $order++;
            if (isset($out[$k])) {
                $g = &$out[$k];
                $g['count']++;
                if ($time < $g['first']) { $g['first'] = $time; }
                if ($time < $g['last']) { unset($g); continue; }
            } else {
                $out[$k] = ['key' => $k, 'src' => $f['src'], 'label' => $f['label'], 'site' => $site, 'level' => $e['level'], 'count' => 1, 'first' => $time, 'dated' => $dated];
                $g = &$out[$k];
            }
            // The newest one is shown
            $g['last'] = $time; $g['order'] = $order; $g['e'] = $e;
            unset($g);
        }
    }
    usort($out, function ($a, $b) { return $b['last'] - $a['last'] ?: $b['order'] - $a['order']; });
    foreach ($out as &$g) {
        $e = $g['e'];
        $s = $g['site'] === null ? null : find_site($g['site']);
        $dirs = [];
        foreach ($s ? site_dirs($s) : [] as $d) { $dirs[] = "$d/"; $dirs[] = str_replace('/', '\\', "$d/"); }
        $short = function ($t) use ($dirs) { return $dirs ? str_ireplace($dirs, '', (string) $t) : (string) $t; };
        $g += ['title' => clip($e['title'], 2000), 'file' => $e['file'], 'line' => $e['line'], 'short' => $e['file'] === null ? null : slashes($short($e['file'])), 'trace' => clip($short($e['trace']), 12000), 'part' => part_of($e)];
        unset($g['e'], $g['order']);
    }
    return ['list' => $out, 'cut' => $cut];
}
function clip($s, $n) { return strlen($s) <= $n ? $s : rtrim(preg_replace('~[\x80-\xBF]+$~', '', substr($s, 0, $n)), "\xC0..\xFF") . ' ...'; }

// ---------------------------------------------------------------- clearing

// Rewrites a log with what $keep returns, without losing what is written meanwhile. Returns bytes freed, or false
function rewrite($file, $keep) {
    $h = @fopen($file, 'r+b');
    if (!$h) { return false; }
    $old = (string) stream_get_contents($h);
    $new = $keep($old);
    $more = (string) stream_get_contents($h);
    if ($new !== $old) {
        ftruncate($h, 0);
        rewind($h);
        fwrite($h, $new . $more);
    }
    fclose($h);
    clearstatcache();
    return strlen($old) - strlen($new);
}
// Empties the logs of a site, of a service, or all of them (null). Returns bytes freed, apps that are
// running and logs that could not be changed.
function clear_logs($target) {
    $freed = 0;
    $busy = [];
    $failed = [];
    $site = $target !== null && find_site($target) !== null;
    $files = log_files(true);
    if ($target === null || $site) {
        // Laravel may have more daily logs than are read
        foreach (sites() as $s) {
            if ($s['type'] !== 'laravel' || ($site && $s['name'] !== $target)) { continue; }
            foreach (glob(addcslashes($s['dir'], '[]*?{}') . '/storage/logs/laravel*.log') ?: [] as $f) { $files[] = ['file' => $f, 'kind' => 'laravel', 'src' => 'laravel', 'label' => 'Laravel', 'site' => $s['name']]; }
        }
    }
    foreach ($files as $f) {
        if ($f['kind'] === 'app' && ($target === null || $f['site'] === $target)) {
            // A running app writes at a fixed position, so emptying its log would leave a hole
            $c = json_decode((string) @file_get_contents(root_dir() . '/config/initdev.json'), true);
            $port = isset($c['sites'][$f['site']]['port']) ? (int) $c['sites'][$f['site']]['port'] : 0;
            $up = false;
            foreach (['127.0.0.1', '[::1]'] as $ip) { if ($port && ($x = @fsockopen($ip, $port, $no, $err, 0.3))) { fclose($x); $up = true; break; } }
            if ($up) { $busy[] = $f['site']; continue; }
        }
        if ($target === null || $f['src'] === $target || ($site && $f['site'] === $target)) { $n = rewrite($f['file'], function () { return ''; }); }
        elseif ($site && $f['site'] === null && ($f['kind'] === 'php' || $f['kind'] === 'nginx')) {
            // A shared log: only the entries of this site go
            $n = rewrite($f['file'], function ($t) use ($f, $target) {
                $out = '';
                $hit = false;
                foreach (split_log($f['kind'], rtrim($t, "\r\n")) as $lines) {
                    if (site_of(parse_entry($f, $lines)) === $target) { $hit = true; } else { $out .= implode("\n", $lines) . "\n"; }
                }
                return $hit ? $out : $t;
            });
        } else { continue; }
        if ($n === false) { $failed[] = $f['label'] . ($f['site'] === null ? '' : " ($f[site])"); } else { $freed += $n; }
    }
    return ['freed' => $freed, 'busy' => array_values(array_unique($busy)), 'failed' => array_values(array_unique($failed))];
}
