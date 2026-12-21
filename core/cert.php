<?php
// Creates the InitDev local certificate authority (CA) and the certificate used by Nginx.
// Usage: php cert.php <ca-folder> <output-folder> <file-with-one-host-per-line>
// The CA carries a critical name constraint: it can only vouch for *.test names, so even a
// leaked CA key cannot be used to impersonate a real website.

error_reporting(E_ALL & ~E_DEPRECATED);
ini_set('display_errors', 'stderr');

function stop($message) {
    while ($e = openssl_error_string()) { $message .= "\n  $e"; }
    fwrite(STDERR, $message . "\n");
    exit(1);
}
function save($file, $text) {
    if (file_put_contents("$file.new", $text) === false) { stop("Cannot write $file"); }
    if (!rename("$file.new", $file)) { stop("Cannot replace $file"); }
}

if (!extension_loaded('openssl')) { stop('The PHP openssl extension is not loaded'); }
list(, $caDir, $outDir, $list) = $argv;
$hosts = array_values(array_filter(array_map('trim', file($list)), 'strlen'));
foreach ($hosts as $h) {
    if (!preg_match('/^[a-z0-9-]+\.test$/', $h)) { stop("Unexpected host name: $h"); }
}
sort($hosts);
$san = [];
foreach ($hosts as $h) { $san[] = "DNS:$h"; $san[] = "DNS:*.$h"; }
$san = implode(',', $san);

foreach ([$caDir, $outDir] as $d) { if (!is_dir($d) && !mkdir($d, 0700, true)) { stop("Cannot create $d"); } }
$caCrt = "$caDir/ca.crt"; $caKey = "$caDir/ca.key";
$crt = "$outDir/sites.crt"; $key = "$outDir/sites.key";

$cnf = tempnam(sys_get_temp_dir(), 'idc');
file_put_contents($cnf, <<<CNF
[req]
distinguished_name = dn
prompt = no
[dn]
[ca]
basicConstraints = critical,CA:TRUE,pathlen:0
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
nameConstraints = critical,permitted;DNS:test
[site]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
subjectAltName = $san
CNF
);
register_shutdown_function(function () use ($cnf) { @unlink($cnf); });
$base = ['config' => $cnf, 'digest_alg' => 'sha256', 'private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA];

function issue($subject, $caCert, $caPriv, $days, $section, $base, $crtFile, $keyFile) {
    $k = openssl_pkey_new($base);
    if (!$k) { stop('Cannot create a private key'); }
    $csr = openssl_csr_new($subject, $k, $base);
    if (!$csr) { stop('Cannot create a certificate request'); }
    $x = openssl_csr_sign($csr, $caCert, $caPriv ?: $k, $days, $base + ['x509_extensions' => $section], random_int(1, 0x7fffffff));
    if (!$x) { stop('Cannot sign the certificate'); }
    if (!openssl_x509_export($x, $c) || !openssl_pkey_export($k, $p, null, $base)) { stop('Cannot export the certificate'); }
    save($keyFile, $p);
    save($crtFile, $c);
}

$ca = is_file($caCrt) && is_file($caKey) ? openssl_x509_parse(file_get_contents($caCrt)) : false;
if (!$ca || $ca['validTo_time_t'] < time() + 400 * 86400) {
    issue(['O' => 'InitDev', 'CN' => 'InitDev Local CA'], null, null, 3650, 'ca', $base, $caCrt, $caKey);
    echo "new-ca\n";
}
$caPem = file_get_contents($caCrt);

$now = is_file($crt) && is_file($key) ? openssl_x509_parse(file_get_contents($crt)) : false;
$same = $now
    && str_replace(' ', '', isset($now['extensions']['subjectAltName']) ? $now['extensions']['subjectAltName'] : '') === $san
    && $now['validTo_time_t'] > time() + 30 * 86400
    && openssl_x509_verify(file_get_contents($crt), openssl_pkey_get_public($caPem)) === 1;
if ($same) { exit(0); }
issue(['O' => 'InitDev', 'CN' => 'InitDev local sites'], $caPem, file_get_contents($caKey), 397, 'site', $base, $crt, $key);
echo "new-cert\n";
