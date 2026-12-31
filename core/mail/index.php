<?php
// The InitDev mail page: shows the messages saved by catch.php. Read and delete only, it never sends anything.
// Served by Nginx at http://mail.test and http://localhost/mail/, on this computer only.

ini_set('display_errors', '0');
ini_set('zlib.output_compression', '0');
$dir = dirname(__DIR__, 2) . '/tmp/mail';
require dirname(__DIR__) . '/ui/page.php';

function done($code, $type = 'text/plain; charset=utf-8', $body = '') {
    http_response_code($code);
    header("Content-Type: $type");
    echo $body;
    exit;
}
function json($data) { done(200, 'application/json', json_encode($data, JSON_INVALID_UTF8_SUBSTITUTE | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE)); }

// ---------------------------------------------------------------- reading messages

function to_utf8($s, $charset) {
    $charset = trim((string) $charset, " \t\"'");
    if ($charset !== '' && !preg_match('/^(utf-?8|us-ascii|ascii)$/i', $charset)) {
        $r = @iconv($charset, 'UTF-8//IGNORE', $s);
        if ($r !== false && ($r !== '' || $s === '')) { return $r; }
    }
    if (preg_match('//u', $s)) { return $s; }
    $r = @iconv('Windows-1252', 'UTF-8//IGNORE', $s);
    return $r === false ? $s : $r;
}

// "=?UTF-8?B?...?=" -> text. Neighbouring parts are joined as bytes first, because some
// programs cut a long subject in the middle of a character.
function decode_header($s) {
    $word = '=\?([^?\s*]+)(?:\*[^?\s]*)?\?([bq])\?([^?\s]*)\?=';
    $s = preg_replace_callback("/$word(?:\s+$word)*/i", function ($m) use ($word) {
        preg_match_all("/$word/i", $m[0], $all, PREG_SET_ORDER);
        $out = ''; $bytes = ''; $last = null;
        foreach ($all as $w) {
            $cs = strtolower($w[1]);
            if ($last !== null && $cs !== $last) { $out .= to_utf8($bytes, $last); $bytes = ''; }
            $bytes .= strtolower($w[2]) === 'b' ? base64_decode($w[3]) : quoted_printable_decode(str_replace('_', '=20', $w[3]));
            $last = $cs;
        }
        return $out . to_utf8($bytes, $last);
    }, $s);
    return to_utf8($s, '');
}

// Returns [headers with lower-case names, body]
function split_message($raw) {
    $p = preg_split('/\r?\n\r?\n/', $raw, 2);
    if (preg_match('/^\r?\n/', $raw)) { $p = ['', preg_replace('/^\r?\n/', '', $raw)]; }
    $h = [];
    foreach (explode("\n", preg_replace('/\r?\n[ \t]+/', ' ', $p[0])) as $line) {
        $kv = explode(':', $line, 2);
        if (count($kv) < 2) { continue; }
        $k = strtolower(trim($kv[0]));
        $v = trim($kv[1]);
        $h[$k] = isset($h[$k]) && in_array($k, ['to', 'cc', 'bcc'], true) ? "$h[$k], $v" : (isset($h[$k]) ? $h[$k] : $v);
    }
    return [$h, isset($p[1]) ? $p[1] : ''];
}

// 'text/html; charset="utf-8"' -> ['text/html', ['charset' => 'utf-8']], including RFC 2231 names
function header_params($s) {
    $params = []; $parts = [];
    preg_match_all('/;\s*([^=;\s]+)\s*=\s*("(?:[^"\\\\]|\\\\.)*"|[^;]*)/', $s, $m, PREG_SET_ORDER);
    foreach ($m as $x) {
        $k = strtolower($x[1]);
        $v = trim($x[2]);
        if ($v !== '' && $v[0] === '"') { $v = preg_replace('/\\\\(["\\\\])/', '$1', substr($v, 1, -1)); }
        if (preg_match('/^([^*]+)\*(?:(\d+)(\*?))?$/', $k, $q)) { $parts[$q[1]][isset($q[2]) ? (int) $q[2] : 0] = [$v, !isset($q[2]) || $q[3] === '*']; }
        else { $params[$k] = decode_header($v); }
    }
    foreach ($parts as $k => $list) {
        ksort($list);
        $cs = ''; $text = '';
        foreach ($list as $i => $x) {
            list($v, $encoded) = $x;
            if ($encoded) {
                if ($i === 0 && preg_match("/^([^']*)'[^']*'(.*)$/s", $v, $q)) { $cs = $q[1]; $v = $q[2]; }
                $v = rawurldecode($v);
            }
            $text .= $v;
        }
        $params[$k] = to_utf8($text, $cs);
    }
    return [strtolower(trim(explode(';', $s, 2)[0])), $params];
}

// Collects the text, the HTML and the attachments of a message
function read_part($raw, &$m, $depth = 0) {
    list($h, $body) = split_message($raw);
    list($type, $p) = header_params(isset($h['content-type']) ? $h['content-type'] : 'text/plain');
    list($disp, $dp) = header_params(isset($h['content-disposition']) ? $h['content-disposition'] : '');
    if (strpos($type, 'multipart/') === 0 && isset($p['boundary']) && $p['boundary'] !== '' && $depth < 20) {
        $list = preg_split('/(?:^|\r?\n)--' . preg_quote($p['boundary'], '/') . '(--)?[ \t]*(?:\r?\n|$)/', $body);
        foreach (array_slice($list, 1) as $i => $one) {
            if (trim($one) !== '' && ($i < count($list) - 2 || strpos($body, "--$p[boundary]--") === false)) { read_part($one, $m, $depth + 1); }
        }
        return;
    }
    $enc = strtolower(isset($h['content-transfer-encoding']) ? $h['content-transfer-encoding'] : '');
    if ($enc === 'base64') { $body = base64_decode($body); }
    elseif ($enc === 'quoted-printable') { $body = quoted_printable_decode($body); }

    $name = isset($dp['filename']) ? $dp['filename'] : (isset($p['name']) ? $p['name'] : '');
    $cid = isset($h['content-id']) ? trim($h['content-id'], " \t<>") : '';
    $slot = $type === 'text/html' ? 'html' : ($type === 'text/plain' || $type === '' ? 'text' : null);
    if ($slot && $disp !== 'attachment' && $name === '') {
        $m[$slot] .= ($m[$slot] === '' ? '' : "\n") . to_utf8($body, isset($p['charset']) ? $p['charset'] : '');
        return;
    }
    $m['files'][] = ['name' => $name === '' ? ($type === 'message/rfc822' ? 'message.eml' : 'attachment') : basename(str_replace('\\', '/', $name)),
        'type' => $type, 'cid' => $cid, 'inline' => $cid !== '' && $disp !== 'attachment', 'body' => $body];
}

function mail_file($id) {
    global $dir;
    if (!is_string($id) || !preg_match('/^\d{8}-\d{6}-[0-9a-f]+$/', $id)) { done(400); }
    return "$dir/$id.eml";
}
function load_mail($id) {
    $raw = @file_get_contents(mail_file($id));
    if ($raw === false) { done(404, 'text/plain; charset=utf-8', 'This message was deleted.'); }
    $m = ['raw' => $raw, 'text' => '', 'html' => '', 'files' => []];
    read_part($raw, $m);
    return $m;
}
function mail_time($id) { return gmmktime((int) substr($id, 9, 2), (int) substr($id, 11, 2), (int) substr($id, 13, 2), (int) substr($id, 4, 2), (int) substr($id, 6, 2), (int) substr($id, 0, 4)); }
function mail_ids() {
    global $dir;
    $l = array_map(function ($f) { return basename($f, '.eml'); }, glob("$dir/*.eml") ?: []);
    rsort($l);
    return $l;
}
function field($h, $k) { return isset($h[$k]) ? decode_header($h[$k]) : ''; }

// First words of a message, for the list
function snippet($m, $subject) {
    $s = $m['text'];
    if (trim($s) === '') {
        $s = preg_replace('~<(style|script|head|title)\b.*?</\1\s*>|<!--.*?-->~is', ' ', $m['html']);
        $s = html_entity_decode(strip_tags(preg_replace('/<[^>]+>/', ' $0', (string) $s)), ENT_QUOTES | ENT_HTML5, 'UTF-8');
    }
    // Newsletters pad the preview with invisible characters
    $s = trim((string) preg_replace('/[\s\x{00A0}\x{00AD}\x{034F}\x{200B}-\x{200F}\x{2007}\x{FEFF}]+/u', ' ', $s));
    // Many messages open with their own subject as a heading
    if ($subject !== '' && strpos($s, $subject) === 0) { $s = ltrim(substr($s, strlen($subject)), ' .:-'); }
    return preg_match('/^.{0,160}/us', $s, $x) ? $x[0] : '';
}
// The files that are listed as attachments: pictures shown inside the HTML are not
function attachments($m) {
    return array_filter($m['files'], function ($f) use ($m) { return !($f['inline'] && stripos($m['html'], 'cid:' . $f['cid']) !== false); });
}
// The site that sent it: noted by catch.php, otherwise guessed from an address like wordpress@shop.test
function mail_site($h) {
    if (isset($h['x-initdev-site']) && preg_match('/^[a-z0-9-]+$/', $h['x-initdev-site'])) { return $h['x-initdev-site']; }
    return preg_match('/@(?:[a-z0-9-]+\.)*([a-z0-9-]+)\.test\b/i', isset($h['from']) ? $h['from'] : '', $x) ? strtolower($x[1]) : '';
}

// What the list shows never changes for a message, so it is worked out once and kept in index.json
function mail_rows($ids) {
    global $dir;
    $old = json_decode((string) @file_get_contents("$dir/index.json"), true);
    $old = is_array($old) ? $old : [];
    $rows = [];
    $new = false;
    foreach ($ids as $id) {
        if (!isset($old[$id])) {
            $raw = @file_get_contents("$dir/$id.eml");
            if ($raw === false) { continue; }
            $m = ['text' => '', 'html' => '', 'files' => []];
            read_part($raw, $m);
            $h = split_message($raw)[0];
            $old[$id] = ['from' => field($h, 'from'), 'to' => field($h, 'to'), 'subject' => field($h, 'subject'), 'text' => snippet($m, field($h, 'subject')), 'files' => count(attachments($m)), 'site' => mail_site($h)];
            $new = true;
        }
        $rows[$id] = $old[$id];
    }
    if ($new) { @file_put_contents("$dir/index.json", json_encode($rows, JSON_INVALID_UTF8_SUBSTITUTE | JSON_UNESCAPED_UNICODE), LOCK_EX); }
    return $rows;
}

// Read and starred messages: ['seen' => [id...], 'star' => [id...]]. With $change, saves what it returns.
function mail_state($change = null) {
    global $dir;
    if (!is_dir($dir)) { return ['seen' => [], 'star' => []]; }
    $f = @fopen("$dir/state.json", 'c+');
    if (!$f) { done(500, 'text/plain; charset=utf-8', 'Cannot write state.json'); }
    flock($f, $change ? LOCK_EX : LOCK_SH);
    $s = json_decode((string) stream_get_contents($f), true);
    foreach (['seen', 'star'] as $k) { $s[$k] = isset($s[$k]) && is_array($s[$k]) ? $s[$k] : []; }
    if ($change) {
        $s = $change($s);
        $ids = mail_ids();
        foreach (['seen', 'star'] as $k) { $s[$k] = array_values(array_intersect($ids, $s[$k])); }
        ftruncate($f, 0);
        rewind($f);
        fwrite($f, json_encode($s));
    }
    fclose($f);
    return $s;
}

// ---------------------------------------------------------------- requests

// Only these names: otherwise a website could point its own domain at 127.0.0.1 and read the mail
$host = strtolower(preg_replace('/:\d+$/', '', isset($_SERVER['HTTP_HOST']) ? $_SERVER['HTTP_HOST'] : ''));
if (!in_array($host, ['mail.test', 'localhost', '127.0.0.1'], true)) { done(403, 'text/plain; charset=utf-8', 'Open http://localhost/mail/ instead.'); }
header('X-Content-Type-Options: nosniff');
header('Referrer-Policy: no-referrer');
header('Cache-Control: no-store');

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    // Other websites cannot add this header, so they cannot delete anything
    if (empty($_SERVER['HTTP_X_INITDEV'])) { done(403); }
    $do = isset($_POST['do']) ? $_POST['do'] : '';
    $ids = isset($_POST['ids']) && is_string($_POST['ids']) ? explode(',', $_POST['ids']) : [];
    if (!in_array($do, ['read', 'unread', 'star', 'unstar', 'delete'], true) || !$ids) { done(400); }
    $files = array_map('mail_file', $ids);
    if ($do === 'delete') { foreach ($files as $f) { @unlink($f); } }
    mail_state(function ($s) use ($do, $ids) {
        if ($do !== 'delete') {
            $k = $do === 'read' || $do === 'unread' ? 'seen' : 'star';
            $s[$k] = $do === 'read' || $do === 'star' ? array_merge($s[$k], $ids) : array_diff($s[$k], $ids);
        }
        return $s;
    });
    json(['ok' => true]);
}

if (isset($_GET['list'])) {
    $ids = mail_ids();
    $state = mail_state();
    $tag = md5(json_encode([$ids, $state]));
    if ($_GET['list'] === $tag) { done(204); }
    $seen = array_flip($state['seen']);
    $star = array_flip($state['star']);
    $rows = [];
    foreach (mail_rows($ids) as $id => $r) { $rows[] = ['id' => $id, 'time' => mail_time($id), 'seen' => isset($seen[$id]), 'star' => isset($star[$id])] + $r; }
    json(['tag' => $tag, 'mails' => $rows]);
}

if (isset($_GET['view'])) {
    $m = load_mail($_GET['view']);
    $h = split_message($m['raw'])[0];
    $r = ['id' => $_GET['view'], 'time' => mail_time($_GET['view']), 'subject' => field($h, 'subject'), 'headers' => [], 'html' => trim($m['html']) !== '', 'size' => strlen($m['html']), 'text' => $m['text'], 'files' => []];
    foreach (['From' => 'from', 'To' => 'to', 'Cc' => 'cc', 'Bcc' => 'bcc', 'Reply-To' => 'reply-to'] as $label => $k) { if (field($h, $k) !== '') { $r['headers'][] = [$label, field($h, $k)]; } }
    foreach (attachments($m) as $i => $f) { $r['files'][] = ['n' => $i, 'name' => $f['name'], 'size' => strlen($f['body'])]; }
    json($r);
}

if (isset($_GET['eml'])) {
    $raw = preg_replace('/^X-InitDev-Site:.*\R/', '', load_mail($_GET['eml'])['raw']);
    header('Content-Disposition: attachment; filename="' . $_GET['eml'] . '.eml"');
    done(200, 'message/rfc822', $raw);
}
if (isset($_GET['source'])) { done(200, 'text/plain; charset=utf-8', load_mail($_GET['source'])['html']); }
if (isset($_GET['raw'])) { done(200, 'text/plain; charset=utf-8', preg_replace('/^X-InitDev-Site:.*\R/', '', to_utf8(load_mail($_GET['raw'])['raw'], ''))); }

if (isset($_GET['html'])) {
    $id = $_GET['html'];
    $m = load_mail($id);
    // "sandbox" gives the message an origin of its own: no scripts, no forms, no access to this page
    header("Content-Security-Policy: sandbox allow-popups allow-popups-to-escape-sandbox; default-src 'none'; img-src * data:; media-src *; font-src * data:; style-src * 'unsafe-inline'; form-action 'none'");
    $html = preg_replace_callback('/cid:([^"\'\s)>]+)/i', function ($x) use ($m, $id) {
        foreach ($m['files'] as $i => $f) { if ($f['cid'] !== '' && $f['cid'] === rawurldecode($x[1])) { return "?file=$id&amp;n=$i"; } }
        return $x[0];
    }, $m['html']);
    // Open links in a new tab
    $base = '<base target="_blank">';
    $n = 0;
    $html = preg_replace('/<head\b[^>]*>/i', '$0' . $base, $html, 1, $n);
    if (!$n) { $html = preg_match('/^\s*<!doctype[^>]*>/i', $html, $d) ? $d[0] . $base . substr($html, strlen($d[0])) : $base . $html; }
    done(200, 'text/html; charset=utf-8', $html);
}

if (isset($_GET['file'])) {
    $files = load_mail($_GET['file'])['files'];
    $n = isset($_GET['n']) ? (int) $_GET['n'] : -1;
    if (!isset($files[$n])) { done(404); }
    $f = $files[$n];
    header("Content-Security-Policy: sandbox; default-src 'none'");
    $show = $f['inline'] && preg_match('~^image/(png|jpe?g|gif|webp|bmp)$~', $f['type']);
    $plain = preg_replace('/[^\x20-\x7e]|["\\\\%]/', '_', $f['name']);
    header('Content-Disposition: ' . ($show ? 'inline' : 'attachment') . "; filename=\"$plain\"; filename*=UTF-8''" . rawurlencode($f['name']));
    done(200, $show ? $f['type'] : 'application/octet-stream', $f['body']);
}

$icons = ['tab' => 'favicon.svg', 'new' => 'favicon.svg', 'logo' => 'logo.svg', 'png' => 'logo.png'];
if (isset($_GET['icon'], $icons[$_GET['icon']])) {
    $file = $icons[$_GET['icon']];
    $data = file_get_contents(__DIR__ . "/$file");
    // The same tab icon with a dot, while there is unread mail
    if ($_GET['icon'] === 'new') { $data = str_replace('</svg>', '<circle cx="50" cy="14" r="13" fill="#e5343d" stroke="#fff" stroke-width="4"/></svg>', $data); }
    header('Cache-Control: max-age=3600');
    done(200, substr($file, -3) === 'svg' ? 'image/svg+xml' : 'image/png', $data);
}

send_page(__DIR__ . '/page.html', "; frame-src 'self'; worker-src blob:");
