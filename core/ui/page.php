<?php
// Shared by the pages of InitDev: home, mail, db and log.

function info() {
    static $i = null;
    if ($i === null) {
        $i = json_decode((string) @file_get_contents(dirname(__DIR__, 2) . '/run/info.json'), true);
        $i = (is_array($i) ? $i : []) + ['version' => '', 'pages' => [], 'defaultPhp' => '', 'port' => 80, 'php' => [], 'usedPhp' => [], 'editor' => ''];
    }
    return $i;
}
// Sends a page with its style, its script and the shortcuts. The nonce lets only these run.
function send_page($file, $more = '') {
    $nonce = bin2hex(random_bytes(12));
    header("Content-Security-Policy: default-src 'none'; script-src 'nonce-$nonce'; style-src 'nonce-$nonce'; img-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'$more");
    header('Content-Type: text/html; charset=utf-8');
    $about = ['pages' => info()['pages'], 'port' => (int) info()['port'], 'editor' => info()['editor']];
    echo strtr(file_get_contents($file), [
        '{{nonce}}' => $nonce,
        '/*keys.css*/' => file_get_contents(__DIR__ . '/keys.css'),
        '/*keys.js*/' => 'const about = ' . json_encode($about, JSON_HEX_TAG | JSON_HEX_AMP) . "\n" . file_get_contents(__DIR__ . '/keys.js'),
    ]);
}
