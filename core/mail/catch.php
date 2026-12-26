<?php
// Stands in for sendmail: PHP pipes every message sent with mail() to this script, which
// saves it for the mail page (index.php) instead of sending it.
// It runs with "php -n", so only functions that are always built in may be used here.

$keep = 200;
$dir = dirname(__DIR__, 2) . '/tmp/mail';
if (!is_dir($dir) && !@mkdir($dir, 0700, true) && !is_dir($dir)) { fwrite(STDERR, "Cannot create $dir\n"); exit(1); }

// The name sorts by time: UTC date, time, microseconds, then a random part
$t = explode(' ', microtime());
$id = gmdate('Ymd-His', (int) $t[1]) . '-' . substr($t[0], 2, 6) . bin2hex(random_bytes(3));
$file = "$dir/$id.eml";

// PHP runs a page from the folder the page is in, so the current folder tells which site sent this
$www = strtolower(str_replace('\\', '/', dirname(__DIR__, 2) . '/www/'));
$cwd = strtolower(str_replace('\\', '/', (string) getcwd())) . '/';
$site = strpos($cwd, $www) === 0 ? trim(preg_replace('/[^a-z0-9-]/', '-', explode('/', substr($cwd, strlen($www)))[0]), '-') : '';

$out = @fopen("$file.part", 'wb');
if (!$out || ($site !== '' && fwrite($out, "X-InitDev-Site: $site\r\n") === false) || stream_copy_to_stream(STDIN, $out) === false || !fclose($out) || !rename("$file.part", $file)) {
    fwrite(STDERR, "Cannot write $file\n");
    exit(1);
}

// Starred messages stay until they are deleted by hand
$state = json_decode((string) @file_get_contents("$dir/state.json"), true);
$star = isset($state['star']) && is_array($state['star']) ? $state['star'] : [];
$all = array_values(array_filter(glob("$dir/*.eml") ?: [], function ($f) use ($star) { return !in_array(basename($f, '.eml'), $star, true); }));
sort($all);
foreach (array_slice($all, 0, -$keep) as $old) { @unlink($old); }
