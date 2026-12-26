<?php
// The InitDev log page, at http://log.test and http://localhost/log/, on this computer only.
// It reads the log files that are already there, only while the page is open. It can also empty them.

ini_set('display_errors', '0');
ini_set('zlib.output_compression', '0');
set_time_limit(60);
require __DIR__ . '/lib.php';

function done($code, $type = 'text/plain; charset=utf-8', $body = '') {
    http_response_code($code);
    header("Content-Type: $type");
    echo $body;
    exit;
}
function json($data) { done(200, 'application/json', json_encode($data, JSON_INVALID_UTF8_SUBSTITUTE | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE)); }
function input($k) { return isset($_POST[$k]) && is_string($_POST[$k]) ? $_POST[$k] : ''; }

// Only these names: otherwise a website could point its own domain at 127.0.0.1 and read the logs
$host = strtolower(preg_replace('/:\d+$/', '', isset($_SERVER['HTTP_HOST']) ? $_SERVER['HTTP_HOST'] : ''));
if (!in_array($host, ['log.test', 'localhost', '127.0.0.1'], true)) { done(403, 'text/plain; charset=utf-8', 'Open http://localhost/log/ instead.'); }
header('X-Content-Type-Options: nosniff');
header('Referrer-Policy: no-referrer');
header('Cache-Control: no-store');

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    // Other websites cannot add this header, so they cannot ask for anything here
    if (empty($_SERVER['HTTP_X_INITDEV'])) { done(403); }
    // The browser runs on this computer, so it knows the time zone that Nginx and MariaDB write in
    utc_offset(input('offset'));
    if (input('do') === 'logs') {
        $state = log_state();
        // Most of the time nothing has changed, and nothing is read
        if (input('state') === $state) { json(['state' => $state, 'same' => true]); }
        $d = logs(input('since') === '' ? null : (int) input('since'));
        // At most 200 for each site and service
        $n = [];
        $list = array_values(array_filter($d['list'], function ($g) use (&$n) { $k = $g['site'] . '|' . $g['src']; $n[$k] = isset($n[$k]) ? $n[$k] + 1 : 1; return $n[$k] <= 200; }));
        json(['state' => $state, 'list' => $list, 'more' => count($list) < count($d['list']), 'cut' => count($d['cut']) > 0,
            'sites' => array_map(function ($s) { return ['name' => $s['name'], 'type' => $s['type']]; }, sites()), 'services' => service_files()]);
    }
    if (input('do') === 'clear') {
        $t = input('target');
        if ($t !== '' && !find_site($t) && !isset(service_files()[$t])) { done(400); }
        json(clear_logs($t === '' ? null : $t));
    }
    done(400);
}

if (isset($_GET['icon'])) {
    header('Cache-Control: max-age=3600');
    done(200, 'image/svg+xml', file_get_contents(dirname(__DIR__) . '/mail/' . ($_GET['icon'] === 'tab' ? 'favicon.svg' : 'logo.svg')));
}
$nonce = bin2hex(random_bytes(12));
header("Content-Security-Policy: default-src 'none'; script-src 'nonce-$nonce'; style-src 'nonce-$nonce'; img-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
header('Content-Type: text/html; charset=utf-8');
echo str_replace('{{nonce}}', $nonce, file_get_contents(__DIR__ . '/page.html'));
