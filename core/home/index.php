<?php
// Answers the InitDev home page at http://initdev.test/api and http://localhost/api, on this computer only.
// It reads what "dev" wrote about the sites. Changes are left as a request in run/job.request, and the supervisor
// runs the matching dev command. Nothing is started from here.

ini_set('display_errors', '0');
ini_set('zlib.output_compression', '0');
require dirname(__DIR__) . '/ui/page.php';
$root = dirname(__DIR__, 2);

function done($code, $data = null) {
    http_response_code($code);
    header('Content-Type: application/json');
    if ($data !== null) { echo json_encode($data, JSON_INVALID_UTF8_SUBSTITUTE | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE); }
    exit;
}
function input($k) { return isset($_POST[$k]) && is_string($_POST[$k]) ? trim($_POST[$k]) : ''; }
function read_json($f) { $d = json_decode((string) @file_get_contents($f), true); return is_array($d) ? $d : null; }

// Only these names: otherwise a website could point its own domain at 127.0.0.1 and use this page
$host = strtolower(preg_replace('/:\d+$/', '', isset($_SERVER['HTTP_HOST']) ? $_SERVER['HTTP_HOST'] : ''));
if (!in_array($host, ['initdev.test', 'localhost', '127.0.0.1'], true)) { done(403); }
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store');
// Other websites cannot add this header, so they cannot ask for anything here
if ($_SERVER['REQUEST_METHOD'] !== 'POST' || empty($_SERVER['HTTP_X_INITDEV'])) { done(403); }

// Names that Windows already sends to this computer
function known_hosts() {
    $f = getenv('INITDEV_HOSTS') ?: (getenv('SystemRoot') ?: 'C:\\Windows') . '\\System32\\drivers\\etc\\hosts';
    preg_match_all('~^[ \t]*127\.0\.0\.1[ \t]+([^#\r\n]+)~m', (string) @file_get_contents($f), $m);
    return array_flip(preg_split('~\s+~', strtolower(implode(' ', $m[1])), -1, PREG_SPLIT_NO_EMPTY));
}
function site_list() {
    global $root;
    $hosts = known_hosts();
    $out = [];
    foreach (read_json("$root/run/sites.json") ?: [] as $s) { $s['ready'] = isset($hosts["$s[name].test"]); if (!is_dir($s['dir'])) { $s['dir'] = ''; } $out[] = $s; }
    return $out;
}
// The job that is running or the last one, with what it printed
function job() {
    global $root;
    if (is_file("$root/run/job.request")) { $r = read_json("$root/run/job.request") ?: []; return ['id' => isset($r['id']) ? $r['id'] : '', 'what' => isset($r['what']) ? $r['what'] : '', 'name' => isset($r['name']) ? $r['name'] : '', 'code' => null, 'log' => '']; }
    $j = read_json("$root/run/job.json");
    if (!$j) { return null; }
    $t = (string) @file_get_contents("$root/run/job.log", false, null, max(0, (int) @filesize("$root/run/job.log") - 20000));
    $t = preg_replace('~\x1b\[[0-9;?]*[A-Za-z]~', '', str_replace("\0", '', $t));
    // Programs draw progress by returning to the start of the line: keep what is seen last
    $t = preg_replace('~[^\n]*\r(?!\n)~', '', $t);
    return ['log' => trim($t)] + $j;
}

$do = input('do');
if ($do === 'home') {
    $j = job();
    // An old job is of no interest
    if ($j && $j['code'] !== null && time() - (int) $j['time'] > 900) { $j = null; }
    done(200, ['info' => info(), 'sites' => site_list(), 'pagesReady' => isset(known_hosts()['initdev.test']), 'job' => $j]);
}
if ($do === 'job') { done(200, ['job' => job()]); }

// Unread mail and the number of errors of each site. Asked for after the page is drawn.
if ($do === 'counts') {
    $ids = array_map(function ($f) { return basename($f, '.eml'); }, glob(addcslashes($root, '[]*?{}') . '/tmp/mail/*.eml') ?: []);
    $state = read_json("$root/tmp/mail/state.json") ?: [];
    $seen = isset($state['seen']) && is_array($state['seen']) ? $state['seen'] : [];
    require dirname(__DIR__) . '/log/lib.php';
    utc_offset(input('offset'));
    $n = [];
    $other = 0;
    foreach (logs()['list'] as $g) {
        if ($g['level'] !== 'fatal' && $g['level'] !== 'error') { continue; }
        if ($g['site'] === null) { $other++; } else { $n[$g['site']] = isset($n[$g['site']]) ? $n[$g['site']] + 1 : 1; }
    }
    done(200, ['mail' => count(array_diff($ids, $seen)), 'errors' => (object) $n, 'other' => $other]);
}

if ($do === 'run') {
    $what = input('what');
    $name = input('name');
    $php = input('php');
    $refuse = function ($why) { done(422, ['error' => $why]); };
    $sites = array_column(site_list(), null, 'name');
    $job = job();
    if ($job && $job['code'] === null) { $refuse('busy'); }
    if (!in_array($what, ['wordpress', 'laravel', 'php', 'app', 'use-php', 'remove', 'sync'], true)) { done(400); }
    if ($what !== 'sync' && (strlen($name) > 60 || !preg_match('~^[a-z0-9]([a-z0-9-]*[a-z0-9])?$~', $name))) { $refuse('name'); }
    if ($php !== '' && !in_array($php, info()['php'], true)) { $refuse('php'); }
    if (in_array($what, ['wordpress', 'laravel', 'php', 'app'], true)) {
        $dir = "$root/www/$name";
        // Windows keeps some names for devices, and mail, db, log and initdev are the pages of InitDev
        if (preg_match('~^(con|prn|aux|nul|com\d|lpt\d)$~', $name)) { $refuse('name'); }
        if (in_array($name, info()['pages'], true) || isset($sites[$name]) || (is_dir($dir) && count(scandir($dir)) > 2)) { $refuse('taken'); }
    }
    if ($what === 'use-php' && (!isset($sites[$name]) || $php === '')) { $refuse('gone'); }
    // What a failed job left behind may not be in the list yet
    if ($what === 'remove' && !isset($sites[$name]) && !is_dir("$root/www/$name")) { $refuse('gone'); }
    $locale = input('locale');
    if ($locale !== '' && !preg_match('~^[a-z]{2,3}(_[A-Za-z]{2,12}){0,2}$~', $locale)) { $refuse('locale'); }
    $port = (int) input('port');
    if ($what === 'app' && ($port < 1 || $port > 65535)) { $refuse('port'); }

    $r = ['id' => bin2hex(random_bytes(6)), 'what' => $what, 'name' => $what === 'sync' ? '' : $name, 'php' => $php, 'locale' => $locale, 'port' => $port, 'redis' => input('redis') === '1', 'db' => input('db') === '1'];
    // Written under another name first, so that the supervisor never sees half a request
    $tmp = "$root/run/job.request.$r[id]";
    if (@file_put_contents($tmp, json_encode($r)) === false || !@rename($tmp, "$root/run/job.request")) { @unlink($tmp); $refuse('write'); }
    done(200, ['id' => $r['id']]);
}
done(400);
