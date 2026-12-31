# InitDev - a small local web development environment for Windows
# https://inithtml.com | Copyright (c) 2026 Init HTML | MIT License
# Run it through dev.cmd. Works with Windows PowerShell 5.1 and later.

$Version = '1.5.0'
$Repo = 'brokensmile2103/initdev'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { $null = $_ }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch { $null = $_ }

$IsWin = $env:OS -eq 'Windows_NT'
$Self = $PSCommandPath
$Root = Split-Path (Split-Path $Self)
$Mark = 'InitDev'
$TaskName = 'InitDev'
$Latin1 = [Text.Encoding]::GetEncoding(28591)
$Utf8 = New-Object Text.UTF8Encoding $false

# ---------------------------------------------------------------- helpers

function P([string]$rel) { [IO.Path]::Combine($Root, $rel.Replace('/', [IO.Path]::DirectorySeparatorChar)) }
function Fwd([string]$path) { $path.Replace('\', '/') }
function Say($m) { Write-Host $m }
function Ok($m) { Write-Host "  [OK] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  [!]  $m" -ForegroundColor Yellow }
function Step($m) { Write-Host "`n> $m" -ForegroundColor Cyan }
function Fail($m) { throw "InitDev: $m" }
function Ensure-Dir($path) { if (-not (Test-Path -LiteralPath $path)) { [void][IO.Directory]::CreateDirectory($path) } }

function Save-Text([string]$path, [string]$text) {
  Ensure-Dir (Split-Path $path)
  $tmp = "$path.tmp$PID"
  [IO.File]::WriteAllText($tmp, $text, $Utf8)
  Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Write-Log($m) {
  try { [IO.File]::AppendAllText((P 'logs/initdev.log'), ('{0:yyyy-MM-dd HH:mm:ss}  {1}{2}' -f (Get-Date), $m, [Environment]::NewLine), $Utf8) } catch { $null = $_ }
}

function Ask($question, $default) {
  if ($script:AssumeYes) { return $default }
  $a = Read-Host "$question [$default]"
  if ([string]::IsNullOrWhiteSpace($a)) { $default } else { $a.Trim() }
}
function Ask-Yes($question, [bool]$default = $true) {
  $d = if ($default) { 'y' } else { 'n' }
  (Ask "$question (y/n)" $d) -match '^[yY]'
}

# Run an external program without letting stderr stop the script.
# On success: return stdout only, so warnings on stderr never mix with results.
# On failure (or with -All): return both, for error reporting.
function Invoke-Native([string]$exe, [string[]]$argv, [switch]$All) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $raw = @(& $exe @argv 2>&1) } finally { $ErrorActionPreference = $old }
  $both = $All -or $LASTEXITCODE -ne 0
  foreach ($x in $raw) { if ($both -or $x -isnot [Management.Automation.ErrorRecord]) { "$x" } }
}
function Invoke-Live([string]$exe, [string[]]$argv) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { & $exe @argv | Out-Host } finally { $ErrorActionPreference = $old }
  if ($LASTEXITCODE -ne 0) { Fail "Command failed (exit code $LASTEXITCODE): $(Split-Path $exe -Leaf) $($argv -join ' ')" }
}

# Start a background process without a window
function Start-Hidden([string]$exe, [string]$arguments, [string]$cwd, [hashtable]$envs) {
  $i = New-Object Diagnostics.ProcessStartInfo
  $i.FileName = $exe
  $i.Arguments = $arguments
  $i.WorkingDirectory = $cwd
  $i.UseShellExecute = $false
  $i.CreateNoWindow = $true
  if ($envs) { foreach ($k in $envs.Keys) { $i.EnvironmentVariables[$k] = [string]$envs[$k] } }
  [Diagnostics.Process]::Start($i)
}

function Test-Port([int]$port, [string]$ip = '127.0.0.1') {
  $addr = [Net.IPAddress]::Parse($ip)
  $c = $null
  try {
    $c = New-Object Net.Sockets.TcpClient $addr.AddressFamily
    $c.ConnectAsync($addr, $port).Wait(400) -and $c.Connected } catch { $false } finally { if ($c) { $c.Close() } }
}
function Wait-Until([scriptblock]$test, [int]$seconds) {
  $end = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $end) { if (& $test) { return $true }; Start-Sleep -Milliseconds 300 }
  $false
}

function Format-Size([double]$bytes) {
  if ($bytes -ge 1GB) { return '{0:N1} GB' -f ($bytes / 1GB) }
  if ($bytes -ge 1MB) { return '{0:N0} MB' -f ($bytes / 1MB) }
  '{0:N0} KB' -f [Math]::Ceiling($bytes / 1KB)
}
# Deletes a folder without following links inside it (node_modules may contain some), and including
# read-only files (Git makes some). Returns $true if it is gone.
function Remove-Tree([string]$path) {
  if ($IsWin) { (Start-Hidden $env:ComSpec "/d /s /c `"rd /s /q `"$path`"`"" $Root).WaitForExit() }
  else { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue }
  -not (Test-Path -LiteralPath $path)
}

function Test-Ours($process) { $process -and $process.Path -and $process.Path.StartsWith((P 'bin'), [StringComparison]::OrdinalIgnoreCase) }

# Another program holding a port (IIS, XAMPP...). Returns its name, or $null if the port is free.
function Get-ForeignPortOwner([int]$port) {
  if (-not $IsWin) { return $null }
  $rows = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalAddress -in '127.0.0.1', '0.0.0.0', '::', '::1' }
  foreach ($r in $rows) {
    $p = Get-Process -Id $r.OwningProcess -ErrorAction SilentlyContinue
    if (-not (Test-Ours $p)) {
      if ($r.OwningProcess -eq 4) { return 'Windows (usually IIS / World Wide Web Publishing Service)' }
      return "$($p.ProcessName) (PID $($r.OwningProcess)) $($p.Path)"
    }
  }
  $null
}

function Compare-Ver([string]$v) {
  # "8.4.27-1" -> a string that sorts correctly
  (($v -split '[.\-]') | ForEach-Object { ([int]$_).ToString('D6') }) -join '.'
}

# ---------------------------------------------------------------- configuration

function ConvertTo-Hash($o) {
  if ($o -is [Management.Automation.PSCustomObject]) {
    $h = @{}
    foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hash $p.Value }
    return $h
  }
  $o
}
function Read-Config {
  $c = @{}
  $f = P 'config/initdev.json'
  if (Test-Path $f) { $c = ConvertTo-Hash ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) }
  if (-not $c.defaultPhp) { $c.defaultPhp = '8.3' }
  foreach ($k in 'sites', 'phpPins', 'ports', 'php') { if (-not $c[$k]) { $c[$k] = @{} } }
  if (-not $c.ports.http) { $c.ports.http = 80 }
  if (-not $c.ports.db) { $c.ports.db = 3306 }
  if (-not $c.ports.redis) { $c.ports.redis = 6379 }
  if (-not $c.ports.https) { $c.ports.https = 443 }
  $c
}
function Save-Config($c) { Save-Text (P 'config/initdev.json') ($c | ConvertTo-Json -Depth 8) }

function Test-Installed { Test-Path (P 'config/initdev.json') }
function Assert-Installed { if (-not (Test-Installed)) { Fail 'Not installed yet. Run: dev setup' } }

function Get-PhpAll {
  $dir = P 'bin/php'
  if (-not (Test-Path $dir)) { return }
  Get-ChildItem $dir -Directory | ForEach-Object {
    if ($_.Name -match '^php-(\d+)\.(\d+)\.(\d+(?:-\d+)?)(?:RC\d+|alpha\d+|beta\d+)?-nts' -and (Test-Path (Join-Path $_.FullName 'php-cgi.exe'))) {
      [pscustomobject]@{ Minor = "$($Matches[1]).$($Matches[2])"; Version = "$($Matches[1]).$($Matches[2]).$($Matches[3])"; Dir = $_.FullName; Name = $_.Name }
    }
  }
}
# Each branch (8.3, 8.4...) uses its newest build, unless pinned with "dev use php 8.3.30"
function Get-PhpMap($c) {
  $map = @{}
  foreach ($g in (Get-PhpAll | Group-Object Minor)) {
    $pick = $null
    if ($c.phpPins[$g.Name]) { $pick = $g.Group | Where-Object { $_.Version -eq $c.phpPins[$g.Name] } | Select-Object -First 1 }
    if (-not $pick) { $pick = $g.Group | Sort-Object { Compare-Ver $_.Version } | Select-Object -Last 1 }
    $map[$g.Name] = $pick
  }
  $map
}
function Get-PhpPort([string]$minor) { $a = $minor.Split('.'); 9000 + [int]$a[0] * 10 + [int]$a[1] }
function Get-PhpExe($c, [string]$minor) {
  if (-not $minor) { $minor = $c.defaultPhp }
  $m = (Get-PhpMap $c)[$minor]
  if (-not $m) { Fail "PHP $minor is not installed. Get it with: dev update php $minor" }
  Join-Path $m.Dir 'php.exe'
}

function Get-DbDir($c) { P "bin/mariadb/$($c.mariadb)" }
function Get-DbData($c) { P "data/$($c.mariadb)" }
function Get-DbTool($c, [string[]]$names) {
  foreach ($n in $names) { $f = Join-Path (Join-Path (Get-DbDir $c) 'bin') "$n.exe"; if (Test-Path $f) { return $f } }
  Fail "$($names[0]) not found in $(Get-DbDir $c)"
}
function Get-RedisDir($c) { P "bin/redis/$($c.redis)" }

# ---------------------------------------------------------------- sites

function Test-SiteName([string]$n) {
  if ($n -cnotmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?$') { Fail "Site names may only contain lowercase letters, digits and hyphens. Example: my-shop" }
}
function Get-SiteType([string]$d) {
  if ((Test-Path "$d/wp-config.php") -or (Test-Path "$d/wp-includes")) { return 'wordpress' }
  if (Test-Path "$d/artisan") { return 'laravel' }
  $php = Test-Path "$d/*.php"
  if ((Test-Path "$d/package.json") -and -not $php) { return 'node' }
  if ($php -or (Test-Path "$d/public/index.php") -or (Test-Path "$d/public_html/*.php")) { return 'php' }
  'static'
}
function Get-NodeCommand([string]$d) {
  $pm = if (Test-Path "$d/pnpm-lock.yaml") { 'pnpm' } elseif (Test-Path "$d/yarn.lock") { 'yarn' } elseif ((Test-Path "$d/bun.lockb") -or (Test-Path "$d/bun.lock")) { 'bun' } else { 'npm' }
  if (Test-Path "$d/package.json") {
    $s = ([IO.File]::ReadAllText("$d/package.json", $Utf8) | ConvertFrom-Json).scripts
    if ($s.dev) { return "$pm run dev" }
    if ($s.start) { return "$pm run start" }
  }
  $null
}
function Get-Sites($c) {
  $list = @{}
  $www = P 'www'
  if (Test-Path $www) {
    foreach ($d in (Get-ChildItem $www -Directory)) {
      if ($d.Name.StartsWith('.')) { continue }
      $n = ($d.Name.ToLowerInvariant() -replace '[^a-z0-9-]', '-').Trim('-')
      if ($n) { $list[$n] = $d.FullName }
    }
  }
  foreach ($n in @($c.sites.Keys)) { if ($c.sites[$n].folder) { $list[$n] = $c.sites[$n].folder } }
  foreach ($n in ($list.Keys | Sort-Object)) {
    $o = $c.sites[$n]; if (-not $o) { $o = @{} }
    $dir = $list[$n]
    $type = if ($o.type) { $o.type } else { Get-SiteType $dir }
    $pub = $dir
    if ($type -eq 'laravel' -or ($type -eq 'php' -and -not (Test-Path "$dir/index.php") -and (Test-Path "$dir/public/index.php"))) { $pub = Join-Path $dir 'public' }
    elseif ($type -in 'php', 'static' -and -not (Test-Path "$dir/index.*") -and (Test-Path "$dir/public_html/index.*")) { $pub = Join-Path $dir 'public_html' }
    [pscustomobject]@{
      Name = $n; Host = "$n.test"; Type = $type; Dir = $dir; Public = $pub
      Php = $(if ($o.php) { $o.php } else { $c.defaultPhp })
      Port = [int]$o.port; Cmd = $(if ($o.cmd) { $o.cmd } elseif ($type -eq 'node') { Get-NodeCommand $dir }); Auto = [bool]$o.autostart; Https = ([bool]$c.https -and [bool]$o.https)
      Url = $(if ($c.https -and $o.https) { "https://$n.test" } else { "http://$n.test" })
    }
  }
}
function Find-Site($c, [string]$name) {
  if (-not $name) { Fail 'Missing site name. See the list: dev list' }
  $s = Get-Sites $c | Where-Object { $_.Name -eq ($name -replace '\.test$', '') }
  if (-not $s) { Fail "No site named '$name'. See the list: dev list" }
  $s
}
# The database a site uses, read from its own settings. $null if it has none.
function Get-SiteDb($c, $s) {
  $v = @{ Name = $s.Name; Host = '127.0.0.1'; User = 'root'; Password = '' }
  if ($s.Type -eq 'wordpress') {
    $f = Join-Path $s.Dir 'wp-config.php'
    if (-not (Test-Path $f)) { return $null }
    $t = [IO.File]::ReadAllText($f, $Utf8)
    foreach ($k in @($v.Keys)) {
      $m = [regex]::Match($t, "(?m)^\s*define\(\s*['`"]DB_$($k.ToUpperInvariant())['`"]\s*,\s*(?:'([^'`"]*)'|`"([^'`"]*)`")")
      $v[$k] = if ($m.Success) { $m.Groups[1].Value + $m.Groups[2].Value } else { $null }
    }
  } elseif ($s.Type -eq 'laravel') {
    $f = Join-Path $s.Dir '.env'
    if (-not (Test-Path $f)) { return $null }
    $t = [IO.File]::ReadAllText($f, $Utf8)
    if ($t -match '(?m)^\s*DB_CONNECTION\s*=\s*["'']?(sqlite|pgsql|sqlsrv)') { return $null }
    foreach ($p in @(@('Name', 'DATABASE'), @('Host', 'HOST'))) {
      $m = [regex]::Match($t, "(?m)^\s*DB_$($p[1])\s*=\s*[`"']?([^`"'\r\n#]*)")
      $v[$p[0]] = if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null }
    }
  }
  if (-not $v.Name) { return $null }
  $v.Local = "$($v.Host)" -match "^(localhost|127\.0\.0\.1|::1|\[::1\])(:$($c.ports.db))?$"
  $v
}
function Set-SiteOption($c, [string]$name, [hashtable]$values) {
  if (-not $c.sites[$name]) { $c.sites[$name] = @{} }
  foreach ($k in $values.Keys) { $c.sites[$name][$k] = $values[$k] }
}
function Get-FreeAppPort($c) {
  $used = @($c.sites.Values | ForEach-Object { [int]$_.port })
  $p = 3000
  while ($p -in $used) { $p++ }
  $p
}
function Read-AppState([string]$name) {
  $f = P "run/app-$name.json"
  if (Test-Path $f) { try { return ConvertTo-Hash ([IO.File]::ReadAllText($f) | ConvertFrom-Json) } catch { $null = $_ } }
  @{}
}

# ---------------------------------------------------------------- PHP settings: dev php

function Get-PhpSettings($c) {
  $v = [ordered]@{ upload = '512M'; time = '300'; memory = '512M'; vars = '5000'; timezone = 'UTC' }
  foreach ($k in @($v.Keys)) { if ($null -ne $c.php[$k]) { $v[$k] = "$($c.php[$k])" } }
  $v
}
$PhpNames = [ordered]@{ upload = 'upload_max_filesize'; time = 'max_execution_time'; memory = 'memory_limit'; vars = 'max_input_vars'; timezone = 'date.timezone' }

# The value PHP ends up with: the last line wins, so custom.ini is taken into account
function Get-IniValue([string]$file, [string]$name) {
  if (-not (Test-Path $file)) { return $null }
  $m = [regex]::Matches([IO.File]::ReadAllText($file, $Utf8), "(?mi)^[ \t]*$([regex]::Escape($name))[ \t]*=[ \t]*[`"']?([^`"';\r\n]*)")
  if ($m.Count) { $m[$m.Count - 1].Groups[1].Value.Trim() }
}
function ConvertTo-Mb([string]$size) {
  if ($size -notmatch '^(\d+)\s*([kmg]?)') { return 0 }
  $n = [double]$Matches[1]
  switch ($Matches[2]) { 'k' { $n *= 1KB } 'm' { $n *= 1MB } 'g' { $n *= 1GB } }
  [int64][Math]::Ceiling($n / 1MB)
}
# Nginx has limits of its own. They follow PHP, so an upload is never stopped before it reaches PHP.
function Get-NginxLimits($c) {
  $body = 512; $time = 3600
  foreach ($m in (Get-PhpMap $c).Values) {
    $ini = Join-Path $m.Dir 'php.ini'
    $p = Get-IniValue $ini 'post_max_size'
    if ($null -ne $p -and $body -ne 0) { $mb = ConvertTo-Mb $p; $body = if ($mb -eq 0) { 0 } else { [Math]::Max($body, $mb) } }
    $t = Get-IniValue $ini 'max_execution_time'
    if ($t -match '^\d+$') { $time = [Math]::Max($time, $(if ([int64]$t -eq 0) { 86400 } else { [int64]$t + 60 })) }
  }
  @{ Body = "${body}m"; Time = "${time}s" }
}

function Show-PhpSettings($c) {
  $set = Get-PhpSettings $c
  foreach ($m in ((Get-PhpMap $c).Values | Sort-Object { Compare-Ver $_.Minor })) {
    Say "PHP $($m.Version)$(if ($m.Minor -eq $c.defaultPhp) { '  (default)' })"
    foreach ($k in $PhpNames.Keys) {
      $now = Get-IniValue (Join-Path $m.Dir 'php.ini') $PhpNames[$k]
      $note = if ($now -ne $set[$k]) { 'from config\php\custom.ini or ' + $m.Minor + '.ini' } elseif ($null -ne $c.php[$k]) { 'changed' }
      Say ('  {0,-10} {1,-20} {2,-22} {3}' -f $k, $now, $PhpNames[$k], $note).TrimEnd()
    }
  }
  Say '  Change one: dev php set upload 1G   |   back to the default: dev php reset [name]'
}
function Invoke-PhpSettings([string]$what, [string]$key, [string]$value) {
  $c = Read-Config
  if (-not $what) { Show-PhpSettings $c; return }
  $usage = "Usage: dev php | dev php set <name> <value> | dev php reset [name]`nNames: $($PhpNames.Keys -join ', '). Put any other setting in config\php\custom.ini, then run: dev sync"
  if ($what -notin 'set', 'reset' -or ($key -and -not $PhpNames.Contains($key)) -or ($what -eq 'set' -and (-not $key -or -not $value))) { Fail $usage }
  if ($what -eq 'reset') {
    if ($key) { $c.php.Remove($key) } else { $c.php = @{} }
  } else {
    if ($key -in 'upload', 'memory') {
      $value = $value.ToUpperInvariant() -replace 'B$', ''
      if ($value -match '^\d+$') { $value += 'M' }
      if ($value -notmatch '^[1-9]\d{0,5}[KMG]$' -and -not ($key -eq 'memory' -and $value -eq '-1')) { Fail "'$value' is not a size. Examples: 64M, 512M, 2G$(if ($key -eq 'memory') { ', or -1 for no limit' })" }
    } elseif ($key -eq 'timezone') {
      $code = 'foreach (DateTimeZone::listIdentifiers(DateTimeZone::ALL_WITH_BC) as $z) { if (!strcasecmp($z, $argv[1])) { echo $z; exit; } }'
      $zone = "$(Invoke-Native (Get-PhpExe $c) @('-n', '-r', $code, '--', $value))"
      if (-not $zone) { Fail "PHP does not know the time zone '$value'. Example: Asia/Ho_Chi_Minh. Full list: https://www.php.net/timezones" }
      $value = $zone
    } elseif ($value -notmatch '^\d{1,6}$' -or ($key -eq 'vars' -and [int]$value -lt 1)) { Fail "'$value' is not a whole number$(if ($key -eq 'time') { ' of seconds (0 = no limit)' })" }
    $c.php[$key] = $value
  }
  Save-Config $c
  Sync-All $c
  if (Test-Running) { [void](Wait-Until { Test-Port (Get-PhpPort $c.defaultPhp) } 15) }
  Show-PhpSettings $c
  if ($what -eq 'set') {
    foreach ($m in (Get-PhpMap $c).Values) {
      if ((Get-IniValue (Join-Path $m.Dir 'php.ini') $PhpNames[$key]) -ne $value) { Warn "PHP $($m.Minor) keeps the value from config\php\custom.ini or config\php\$($m.Minor).ini. Remove the line there to use $value." }
    }
  }
}

# ---------------------------------------------------------------- generated configuration

function Write-PhpIni($c, $php) {
  $ext = Join-Path $php.Dir 'ext'
  $ini = Join-Path $php.Dir 'php.ini'
  if ((Test-Path $ini) -and -not (Select-String -LiteralPath $ini -Pattern '^; InitDev' -Quiet)) { Move-Item $ini "$ini.orig" -Force }
  $l = New-Object Collections.Generic.List[string]
  $l.Add('; InitDev generates this file. Do not edit it directly.')
  $l.Add('; To change settings: config\php\custom.ini (all versions) or config\php\' + $php.Minor + '.ini, then run: dev restart')
  $l.Add('[PHP]')
  $l.Add("extension_dir = `"$(Fwd $ext)`"")
  foreach ($n in 'bz2', 'curl', 'fileinfo', 'gd', 'gd2', 'gmp', 'intl', 'mbstring', 'exif', 'mysqli', 'openssl', 'pdo_mysql', 'pdo_sqlite', 'soap', 'sockets', 'sodium', 'sqlite3', 'xsl', 'zip') {
    if (Test-Path (Join-Path $ext "php_$n.dll")) { $l.Add("extension = $n") }
  }
  if (Test-Path (Join-Path $ext 'php_opcache.dll')) { $l.Add('zend_extension = opcache') }
  $cache = P "tmp/opcache/$($php.Minor)"
  foreach ($d in $cache, (P 'tmp/php'), (P 'tmp/sessions')) { Ensure-Dir $d }
  $ca = Fwd (P $(if ($c.https -and (Test-Path (P 'config/ssl/cacert.pem'))) { 'config/ssl/cacert.pem' } else { 'bin/tools/cacert.pem' }))
  $set = Get-PhpSettings $c
  $l.Add(@"
memory_limit = $($set.memory)
max_execution_time = $($set.time)
max_input_vars = $($set.vars)
post_max_size = $((ConvertTo-Mb $set.upload) + 8)M
upload_max_filesize = $($set.upload)
display_errors = On
display_startup_errors = On
log_errors = On
error_reporting = E_ALL
error_log = "$(Fwd (P "logs/php-$($php.Minor).log"))"
sys_temp_dir = "$(Fwd (P 'tmp/php'))"
upload_tmp_dir = "$(Fwd (P 'tmp/php'))"
session.save_path = "$(Fwd (P 'tmp/sessions'))"
date.timezone = $($set.timezone)
cgi.fix_pathinfo = 1
curl.cainfo = "$ca"
openssl.cafile = "$ca"
opcache.enable = 1
opcache.revalidate_freq = 0
opcache.file_cache = "$(Fwd $cache)"
opcache.file_cache_fallback = 1
"@)
  $own = foreach ($f in (P 'config/php/custom.ini'), (P "config/php/$($php.Minor).ini")) {
    if (Test-Path $f) { "; --- $(Split-Path $f -Leaf)"; [IO.File]::ReadAllText($f, $Utf8) }
  }
  # mail() hands messages to the mail page, unless the user set up a mail server or program
  if ("$($own -join "`n")" -notmatch '(?mi)^[ \t]*(SMTP|sendmail_path)[ \t]*=') { $l.Add("sendmail_path = '$(Get-SendmailCommand (Join-Path $php.Dir 'php.exe'))'") }
  foreach ($x in $own) { $l.Add($x) }
  Save-Text $ini (($l -join "`n") + "`n")
}

# ---------------------------------------------------------------- pages: initdev.test, mail.test, db.test and log.test
# core/home lists the sites, links to the other pages and adds, changes or removes sites. For that it leaves a request
# for the supervisor, which runs the matching dev command (see "jobs" below).
# core/mail/catch.php saves what PHP sends with mail(), core/mail/index.php shows it. core/db/index.php shows
# the databases, read only, and core/log/index.php the logs. They use what is already running, there is no extra service.

$Pages = 'initdev', 'mail', 'db', 'log'
function Get-SendmailCommand([string]$php) { "`"$php`" -n `"$(P 'core/mail/catch.php')`" -t" }
# The pages that have a .test name of their own. A site of the user with the same name comes first.
function Get-PageNames($c) { $taken = @(Get-Sites $c | ForEach-Object Name); $Pages | Where-Object { $_ -notin $taken } }
function Get-PageUrl($c, [string]$page) {
  if (@(Get-PageNames $c) -contains $page -and [IO.File]::ReadAllText((Get-HostsPath), $Latin1) -match "(?m)^[ \t]*127\.0\.0\.1[ \t]+$page\.test\b") { return "http://$page.test" }
  if ($page -eq 'initdev') { 'http://localhost' } else { "http://localhost/$page/" }
}
function Get-HomeConf($c) {
  # Only for the files of the home page: /mail, /db and /log below this server send their own headers
  $h = @"
            add_header Cache-Control no-cache;
            add_header X-Content-Type-Options nosniff;
            add_header Referrer-Policy no-referrer;
            add_header Content-Security-Policy "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'";
"@
  @"
        gzip off;
        root "$(Fwd (P 'core/home'))";
        location / {
$h
            try_files /index.html =404;
        }
        location ~ ^/home\.(js|css)`$ {
$h
        }
        location ~ ^/keys\.(js|css)`$ { root "$(Fwd (P 'core/ui'))";
$h
        }
        location ~ ^/(logo|favicon)\.svg`$ { root "$(Fwd (P 'core/mail'))"; }
$(Get-PageConf $c 'home' '= /api')
"@
}
function Get-PageConf($c, [string]$page, [string]$path) {
  # Nothing to gain from gzip on the same computer
  "        location $path {`n            gzip off;`n            root `"$(Fwd (P "core/$page"))`";`n            rewrite ^ /index.php break;`n            include `"$(Fwd (P 'config/nginx/fastcgi.conf'))`";`n            fastcgi_pass 127.0.0.1:$(Get-PhpPort $c.defaultPhp);`n        }"
}
function Open-Page([string]$page) {
  Assert-Running
  $c = Read-Config
  $url = Get-PageUrl $c $page
  Say $url
  if (@(Get-PageNames $c) -contains $page -and $url -like '*localhost*') { Say "  To use the shorter http://$page.test, run dev sync once." }
  Start-Process $url
}

function Test-Ipv6Loopback {
  try { $t = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::IPv6Loopback), 0; $t.Start(); $t.Stop(); $true } catch { $false }
}

function Write-DbConfig($c) {
  $bind = '127.0.0.1'
  # PHP often tries ::1 first for "localhost"; listen on both to avoid the delay
  if (Test-Ipv6Loopback) { $bind = '127.0.0.1,::1' }
  Ensure-Dir (P 'tmp/db')
  Save-Text (P 'config/mariadb.ini') @"
# Generated by InitDev. Add your own settings in config/mariadb-custom.ini
[mysqld]
basedir = "$(Fwd (Get-DbDir $c))"
datadir = "$(Fwd (Get-DbData $c))"
tmpdir = "$(Fwd (P 'tmp/db'))"
log-error = "$(Fwd (P 'logs/mariadb.log'))"
port = $($c.ports.db)
bind-address = $bind
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_520_ci
max_allowed_packet = 256M
max_connect_errors = 1000000
innodb_buffer_pool_size = 256M
innodb_flush_log_at_trx_commit = 2
innodb_strict_mode = OFF
$(if (Test-Path (P 'config/mariadb-custom.ini')) { [IO.File]::ReadAllText((P 'config/mariadb-custom.ini'), $Utf8) })
"@
}

function Write-RedisConfig($c) {
  Save-Text (P 'config/redis.conf') @"
bind 127.0.0.1
port $($c.ports.redis)
save ""
appendonly no
dir "$(Fwd (P 'run'))"
logfile "$(Fwd (P 'logs/redis.log'))"
maxmemory 512mb
maxmemory-policy allkeys-lru
"@
}

function Get-SiteConf($c, $s) {
  $custom = P "config/nginx/custom/$($s.Name).conf"
  $inc = if (Test-Path $custom) { "    include `"$(Fwd $custom)`";`n" } else { '' }
  $names = "server_name $($s.Host) *.$($s.Host);"
  $listen = "listen 127.0.0.1:$($c.ports.http);"
  $before = ''
  if (Test-HttpsReady $c) {
    $ssl = "listen 127.0.0.1:$($c.ports.https) ssl;"
    if ($s.Https) {
      # 302, not 301: browsers remember a 301 even after HTTPS is turned off again
      $before = "server {`n    $listen`n    $names`n    access_log off;`n    return 302 https://`$host`$request_uri;`n}`n"
      $listen = $ssl
    } else { $listen += "`n    $ssl" }
  }
  $head = $before + @"
server {
    $listen
    $names
    access_log off;
$inc
"@
  if ($s.Type -eq 'node' -or $s.Type -eq 'app') {
    $h = (Read-AppState $s.Name).host
    if (-not $h) { $h = '127.0.0.1' }
    return $head + @"
    location / {
        proxy_pass http://${h}:$($s.Port);
        proxy_http_version 1.1;
        proxy_set_header Host `$host;
        proxy_set_header X-Real-IP `$remote_addr;
        proxy_set_header X-Forwarded-For `$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Host `$host;
        proxy_set_header X-Forwarded-Proto `$scheme;
        proxy_set_header Upgrade `$http_upgrade;
        proxy_set_header Connection `$connection_upgrade;
        proxy_read_timeout 3600s;
        proxy_buffering off;
    }
    error_page 502 504 /__initdev_app_off.html;
    location = /__initdev_app_off.html { internal; root "$(Fwd (P 'core/pages'))"; }
}
"@
  }
  $loc = if ($s.Type -eq 'static') { 'location / { autoindex on; try_files $uri $uri/ =404; }' }
  else { 'location / { try_files $uri $uri/ /index.php?$query_string; }' }
  $head + @"
    root "$(Fwd $s.Public)";
    index index.php index.html index.htm;
    location ~ /\.(?!well-known) { deny all; }
    $loc
    location ~ \.php`$ {
        try_files `$uri =404;
        include "$(Fwd (P 'config/nginx/fastcgi.conf'))";
        fastcgi_pass 127.0.0.1:$(Get-PhpPort $s.Php);
    }
}
"@
}

function Write-NginxConfig($c) {
  $src = P "bin/nginx/$($c.nginx)/conf"
  Ensure-Dir (P 'config/nginx/custom')
  $sites = P 'config/nginx/sites'
  Ensure-Dir $sites
  foreach ($d in 'run/nginx/logs', 'run/nginx/temp') { Ensure-Dir (P $d) }
  $limit = Get-NginxLimits $c
  $pageNames = @(Get-PageNames $c)
  $mime = [IO.File]::ReadAllText((Join-Path $src 'mime.types'), $Utf8)
  Save-Text (P 'config/nginx/mime.types') $mime
  Save-Text (P 'config/nginx/fastcgi.conf') ([IO.File]::ReadAllText((Join-Path $src 'fastcgi.conf'), $Utf8) + "`nfastcgi_read_timeout $($limit.Time);`nfastcgi_buffers 32 32k;`nfastcgi_buffer_size 64k;`n")
  Save-Text (P 'config/nginx/nginx.conf') @"
# Generated by InitDev. Per-site rules: config/nginx/custom/<name>.conf
$(if (-not $IsWin) { 'user root;' })
worker_processes 1;
error_log "$(Fwd (P 'logs/nginx.log'))" warn;
pid "$(Fwd (P 'run/nginx.pid'))";
events { worker_connections 1024; }
http {
    include "$(Fwd (P 'config/nginx/mime.types'))";
    default_type application/octet-stream;
    charset utf-8;
    access_log off;
    server_tokens off;
    client_max_body_size $($limit.Body);
    server_names_hash_bucket_size 128;
    keepalive_timeout 65;
    gzip on;
    gzip_types text/css application/javascript application/json image/svg+xml;
$(if (Test-HttpsReady $c) { "    ssl_certificate `"$(Fwd (P 'config/ssl/sites.crt'))`";`n    ssl_certificate_key `"$(Fwd (P 'config/ssl/sites.key'))`";`n    ssl_protocols TLSv1.2 TLSv1.3;`n" })
    map `$http_upgrade `$connection_upgrade { default upgrade; '' close; }
    server {
        listen 127.0.0.1:$($c.ports.http) default_server;
$(if (Test-HttpsReady $c) { "        listen 127.0.0.1:$($c.ports.https) ssl default_server;" })
        server_name _;
        root "$(Fwd (P 'core/pages'))";
        location / { try_files /index.html =404; }
    }
    server {
        listen 127.0.0.1:$($c.ports.http);
        server_name localhost 127.0.0.1;
$(Get-HomeConf $c)
$(('mail', 'db', 'log' | ForEach-Object { "        location = /$_ { return 302 http://`$http_host/$_/; }`n$(Get-PageConf $c $_ "^~ /$_/")" }) -join "`n")
    }
$(($pageNames | ForEach-Object { "    server {`n        listen 127.0.0.1:$($c.ports.http);`n$(if (Test-HttpsReady $c) { "        listen 127.0.0.1:$($c.ports.https) ssl;`n" })        server_name $_.test;`n$(if ($_ -eq 'initdev') { Get-HomeConf $c } else { Get-PageConf $c $_ '/' })`n    }" }) -join "`n")
    include "$(Fwd $sites)/*.conf";
}
"@
  $keep = @{}
  $map = Get-PhpMap $c
  foreach ($s in (Get-Sites $c)) {
    if ($s.Type -notin 'node', 'app', 'static' -and -not $map[$s.Php]) { Warn "$($s.Host) needs PHP $($s.Php), which is not installed. Get it with: dev update php $($s.Php)" }
    Save-Text (Join-Path $sites "$($s.Name).conf") (Get-SiteConf $c $s)
    $keep["$($s.Name).conf"] = 1
  }
  Get-ChildItem $sites -Filter *.conf | Where-Object { -not $keep[$_.Name] } | Remove-Item -Force
}

function Write-Shims($c) {
  $d = P 'shims'
  Ensure-Dir $d
  $db = '"%~dp0..\bin\mariadb\' + $c.mariadb + '\bin\{0}.exe" %*'
  $w = @{
    'composer' = 'php "%~dp0..\bin\tools\composer.phar" %*'
    'wp'       = 'php "%~dp0..\bin\tools\wp-cli.phar" %*'
    'redis-cli' = '"%~dp0..\bin\redis\' + $c.redis + '\redis-cli.exe" %*'
  }
  foreach ($pair in @(@('mysql', 'mariadb'), @('mysqldump', 'mariadb-dump'))) {
    $exe = if (Test-Path (Join-Path (Get-DbDir $c) "bin/$($pair[1]).exe")) { $pair[1] } else { $pair[0] }
    $w[$pair[0]] = $db -f $exe
  }
  foreach ($k in $w.Keys) { Save-Text (Join-Path $d "$k.cmd") ("@" + $w[$k] + "`r`n") }
  # Git Bash does not find .cmd files by their short name. Claude Code and other tools run commands in it.
  $sh = "#!/bin/sh`nhere=`$(cd `"`$(dirname `"`$0`")`" && pwd)`n"
  foreach ($k in $w.Keys) { Save-Text (Join-Path $d $k) ($sh + 'exec ' + $w[$k].Replace('%~dp0', '$here/').Replace('\', '/').Replace('%*', '"$@"') + "`n") }
  Save-Text (Join-Path $d 'dev') ($sh + "unset PSModulePath`nexec powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File `"`$here/../core/initdev.ps1`" `"`$@`"`n")
}

function Set-PhpCurrent($c) {
  $m = (Get-PhpMap $c)[$c.defaultPhp]
  if (-not $m) { return }
  $link = P 'bin/php-current'
  if (Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue) { [IO.Directory]::Delete($link) }
  $kind = if ($IsWin) { 'Junction' } else { 'SymbolicLink' }
  [void](New-Item -ItemType $kind -Path $link -Target $m.Dir)
}

function Write-AllConfig($c) {
  foreach ($d in 'www', 'data', 'logs', 'run', 'tmp', 'backup', 'config/php', 'config/nginx/custom') { Ensure-Dir (P $d) }
  $dirty = $false
  foreach ($s in (Get-Sites $c)) {
    if ($s.Type -in 'node', 'app' -and -not $s.Port) { Set-SiteOption $c $s.Name @{ port = Get-FreeAppPort $c }; $dirty = $true }
  }
  if ($dirty) { Save-Config $c }
  foreach ($m in (Get-PhpMap $c).Values) { Write-PhpIni $c $m }
  Write-DbConfig $c
  Write-RedisConfig $c
  # Never from the supervisor: started by Windows, it may not see the user's profile folder
  if ($c.https -and -not $script:IsSupervisor) { try { [void](Update-Certificate $c) } catch { Warn "HTTPS certificate: $($_.Exception.Message)"; Write-Log "HTTPS certificate: $($_.Exception.Message)" } }
  Write-NginxConfig $c
  Write-SiteList $c
  Write-Info $c
  Write-Shims $c
}
# Tells the database and log pages about the sites
function Write-SiteList($c) {
  $list = @(foreach ($s in (Get-Sites $c)) {
    $x = [ordered]@{ name = $s.Name; type = $s.Type; dir = (Fwd $s.Dir); url = $s.Url }
    if ($s.Type -in 'node', 'app') { $x.port = $s.Port } elseif ($s.Type -ne 'static') { $x.php = $s.Php }
    $d = if ($s.Type -in 'wordpress', 'laravel', 'php') { Get-SiteDb $c $s }
    if ($d -and $d.Local) { $x.db = $d.Name }
    $x
  })
  Save-Text (P 'run/sites.json') (ConvertTo-Json -InputObject $list -Depth 3)
}

# What the pages need to know about this installation
function Write-Info($c) {
  $php = @((Get-PhpMap $c).Values | Sort-Object { Compare-Ver $_.Version } -Descending)
  $used = @(@($c.defaultPhp) + @(Get-Sites $c | Where-Object { $_.Type -notin 'node', 'app', 'static' } | ForEach-Object Php) | Sort-Object -Unique)
  $i = [ordered]@{
    version = $Version; pages = @(Get-PageNames $c); defaultPhp = $c.defaultPhp; port = [int]$c.ports.http
    php = @($php | ForEach-Object Minor); usedPhp = $used; editor = (Get-Editor $c)
  }
  Save-Text (P 'run/info.json') (ConvertTo-Json -InputObject $i -Depth 3)
}
# The editor that opens links such as vscode://file/D:/shop/index.php:12. "editor" in config\initdev.json comes first.
function Get-Editor($c) {
  $known = 'vscode', 'cursor', 'windsurf', 'phpstorm'
  if ($c.editor) { return $(if ($c.editor -in $known) { $c.editor } else { '' }) }
  if ($IsWin) { foreach ($e in $known) { if (Test-Path "Registry::HKEY_CLASSES_ROOT\$e\shell\open\command") { return $e } } }
  # Started by Windows, the supervisor may not see the programs of the user, so what was found before stays
  if ($script:IsSupervisor) { try { return [string]([IO.File]::ReadAllText((P 'run/info.json'), $Utf8) | ConvertFrom-Json).editor } catch { $null = $_ } }
  ''
}

function Get-NginxArgs($c) { "-p `"$(Fwd (P 'run/nginx'))`" -c `"$(Fwd (P 'config/nginx/nginx.conf'))`"" }
function Get-NginxExe($c) { P "bin/nginx/$($c.nginx)/nginx.exe" }
function Test-NginxConfig($c) {
  $out = Invoke-Native (Get-NginxExe $c) @('-p', (Fwd (P 'run/nginx')), '-c', (Fwd (P 'config/nginx/nginx.conf')), '-t')
  # If another server holds the port, nginx -t reports a bind error; that is not a config error
  if ($LASTEXITCODE -ne 0 -and "$out" -notmatch 'syntax is ok') { Fail "Invalid Nginx configuration, keeping the running one:`n$($out -join "`n")" }
}

# ---------------------------------------------------------------- https
# The CA key stays in the Windows user profile: it is private to the user, never ends up in Git,
# and goes away together with the trust setting when Windows is reinstalled.

function Get-CaDir { if ($env:INITDEV_CA) { $env:INITDEV_CA } else { Join-Path $env:LOCALAPPDATA 'InitDev\ca' } }
function Test-HttpsReady($c) { [bool]$c.https -and (Test-Path (P 'config/ssl/sites.crt')) -and (Test-Path (P 'config/ssl/sites.key')) }

# Issues a certificate covering every site. Returns $true if anything changed.
function Update-Certificate($c) {
  $names = @(Get-Sites $c | ForEach-Object Host) + @(Get-PageNames $c | ForEach-Object { "$_.test" })
  if (-not $names.Count) { $names = @('initdev.test') }
  Save-Text (P 'run/cert-hosts.txt') (($names -join "`n") + "`n")
  $out = Invoke-Native (Get-PhpExe $c) @((P 'core/cert.php'), (Fwd (Get-CaDir)), (Fwd (P 'config/ssl')), (Fwd (P 'run/cert-hosts.txt')))
  if ($LASTEXITCODE -ne 0) { Fail "Could not create the certificate:`n$($out -join "`n")" }
  # Let PHP trust the local sites too, so a site can call itself over HTTPS
  $all = [IO.File]::ReadAllText((P 'bin/tools/cacert.pem'), $Utf8).TrimEnd() + "`n`nInitDev Local CA`n" + [IO.File]::ReadAllText((Join-Path (Get-CaDir) 'ca.crt'))
  $f = P 'config/ssl/cacert.pem'
  if (-not (Test-Path $f) -or [IO.File]::ReadAllText($f, $Utf8) -cne $all) { Save-Text $f $all }
  [bool]($out -match '^new-')
}

function Get-CaCert { New-Object Security.Cryptography.X509Certificates.X509Certificate2 (Join-Path (Get-CaDir) 'ca.crt') }
function Use-RootStore([string]$mode, [scriptblock]$work) {
  $st = New-Object Security.Cryptography.X509Certificates.X509Store 'Root', 'CurrentUser'
  $st.Open($mode)
  try { & $work $st } finally { $st.Close() }
}
function Test-CaTrusted {
  if (-not (Test-Path (Join-Path (Get-CaDir) 'ca.crt'))) { return $false }
  $id = (Get-CaCert).Thumbprint
  [bool](Use-RootStore 'ReadOnly' { param($st) $st.Certificates | Where-Object { $_.Thumbprint -eq $id } })
}
# Removes InitDev CAs from the user's trusted roots, except the one with the given thumbprint
function Remove-OldCa([string]$keep) {
  Use-RootStore 'ReadWrite' {
    param($st)
    foreach ($x in @($st.Certificates | Where-Object { $_.Subject -match 'CN=InitDev Local CA' -and $_.Thumbprint -ne $keep })) { $st.Remove($x) }
  }
}
function Add-CaTrust {
  if (Test-CaTrusted) { return }
  Say '  Windows will ask whether to trust "InitDev Local CA". Choose Yes.'
  Say '  It is created on this computer and is only valid for .test domains.'
  try { Use-RootStore 'ReadWrite' { param($st) $st.Add((Get-CaCert)) } }
  catch { Fail 'The certificate was not trusted, so HTTPS stays off. Run dev https on to try again.' }
}

function Enable-Https($c) {
  if (-not (Test-HttpsReady $c)) {
    $o = Get-ForeignPortOwner $c.ports.https
    if ($o) { Fail "Port $($c.ports.https) is in use by $o" }
  }
  Step 'Creating the certificate'
  [void](Update-Certificate $c)
  Add-CaTrust
  Remove-OldCa (Get-CaCert).Thumbprint
  if (-not $c.https) {
    $was = Test-Running
    if ($was) { Stop-All }
    $c.https = $true; Save-Config $c
    Write-AllConfig $c
    if ($was) { Start-All }
  }
}
function Disable-Https($c) {
  $left = @(Get-Sites $c | Where-Object Https | ForEach-Object Name)
  if ($left.Count) { Fail "These sites use https:// as their main address. Switch them back first:`n$(($left | ForEach-Object { "  dev https off $_" }) -join "`n")" }
  $was = Test-Running
  if ($was) { Stop-All }
  $c.https = $false; Save-Config $c
  Write-AllConfig $c
  Say '  Windows may ask to confirm removing "InitDev Local CA". Choose Yes.'
  try { Remove-OldCa '' } catch { Warn 'InitDev Local CA is still trusted. Remove it with certmgr.msc if you like.' }
  foreach ($d in (Get-CaDir), (P 'config/ssl')) { if (Test-Path $d) { Remove-Item $d -Recurse -Force } }
  if ($was) { Start-All }
}

function Get-WpArgs($s) { @((P 'bin/tools/wp-cli.phar'), "--path=$($s.Dir)", '--allow-root', '--skip-plugins', '--skip-themes') }
# Replaces addresses in a WordPress database, also inside serialized values and in JSON (https:\/\/)
function Update-WpUrls([string]$php, [string[]]$wp, [string[]]$from, [string]$to) {
  foreach ($f in $from) {
    foreach ($pair in @(@($f, $to), @($f.Replace('/', '\/'), $to.Replace('/', '\/')))) {
      Invoke-Live $php ($wp + @('search-replace', $pair[0], $pair[1], '--all-tables-with-prefix', '--skip-columns=guid', '--report-changed-only'))
    }
  }
}
# Changes a site's own address between http:// and https://
function Set-SiteScheme($c, $s, [string]$to) {
  $from = if ($to -eq 'https') { 'http' } else { 'https' }
  if ($s.Type -eq 'wordpress') {
    Assert-Running
    $php = Get-PhpExe $c $s.Php
    $wp = Get-WpArgs $s
    $dir = P ('backup/{0}-{1}-{2:yyyyMMdd-HHmmss}' -f $s.Name, $to, (Get-Date))
    Ensure-Dir $dir
    $db = @(Invoke-Native $php ($wp + @('config', 'get', 'DB_NAME')))[-1]
    if ($LASTEXITCODE -ne 0) { Fail "Could not read wp-config.php of $($s.Name): $db" }
    if ((Get-UserDbs $c $c.ports.db) -notcontains $db) { Fail "The database '$db' of $($s.Name) is not on the InitDev MariaDB server" }
    $file = Join-Path $dir "$db.sql"
    Export-Db $c $c.ports.db $db $file
    Ok "Database backup: $file"
    Update-WpUrls $php $wp @("${from}://$($s.Host)") "${to}://$($s.Host)"
    $conf = Join-Path $s.Dir 'wp-config.php'
    if ((Test-Path $conf) -and (Select-String -LiteralPath $conf -Pattern "^\s*define\(\s*['""]WP_(HOME|SITEURL)" -Quiet)) { Warn "wp-config.php defines WP_HOME or WP_SITEURL. Change it to ${to}:// yourself." }
    [void](Invoke-Native (Join-Path (Get-RedisDir $c) 'redis-cli.exe') @('-h', '127.0.0.1', '-p', "$($c.ports.redis)", 'flushall'))
  }
  if ($s.Type -eq 'laravel') {
    $f = Join-Path $s.Dir '.env'
    if (Test-Path $f) {
      $t = [IO.File]::ReadAllText($f, $Utf8)
      $n = $t.Replace("APP_URL=${from}://$($s.Host)", "APP_URL=${to}://$($s.Host)")
      if ($n -cne $t) { Save-Text $f $n; Ok "APP_URL=${to}://$($s.Host)" }
    }
  }
}
function Show-Https($c) {
  if (-not $c.https) { Say 'HTTPS is OFF. Turn it on with: dev https on'; return }
  Say "HTTPS is ON (port $($c.ports.https)). Every site also answers on https://"
  if (Test-CaTrusted) { Ok 'InitDev Local CA is trusted by Windows' } else { Warn 'InitDev Local CA is not trusted yet. Run: dev https on' }
  foreach ($s in (Get-Sites $c | Where-Object Https)) { Say "  Main address: $($s.Url)" }
}
function Invoke-Https([string]$what, [string]$site) {
  $c = Read-Config
  if ($what -in '', 'status') { Show-Https $c; return }
  if ($what -notin 'on', 'off') { Fail 'Usage: dev https on | off | status [site]' }
  $s = if ($site) { Find-Site $c $site }
  if ($what -eq 'off') {
    if (-not $s) { if ($c.https) { Disable-Https $c }; Ok 'HTTPS is off'; return }
    if (-not $s.Https) { Say "$($s.Name) already uses http://"; return }
    Set-SiteScheme $c $s 'http'
  } else {
    if (-not $c.https -or -not (Test-CaTrusted) -or -not (Test-HttpsReady $c)) { Enable-Https $c; $c = Read-Config }
    if (-not $s) {
      Ok 'HTTPS is on. Every site now answers on both http:// and https://'
      Say '  To make https:// the main address of a site: dev https on <name>'
      if (-not (Test-Running)) { Warn 'InitDev is OFF. Start it with: dev start' }
      return
    }
    if ($s.Https) { Say "$($s.Name) already uses https://"; return }
    Set-SiteScheme $c $s 'https'
  }
  Set-SiteOption $c $s.Name @{ https = ($what -eq 'on') }
  Save-Config $c
  Sync-All $c
  Ok (Find-Site $c $s.Name).Url
}

# ---------------------------------------------------------------- supervisor
# A single background process starts and watches all services. The "dev" command talks to
# it through files in run\, so it can be controlled even when Windows started it at logon.

function Open-Lock {
  try { [IO.File]::Open((P 'run/supervisor.lock'), 'OpenOrCreate', 'ReadWrite', 'None') } catch { $null }
}
function Test-Running {
  if (-not (Test-Path (P 'run'))) { return $false }
  $l = Open-Lock
  if ($l) { $l.Close(); return $false }
  $true
}

function Get-WantedServices($c) {
  $w = [ordered]@{}
  $w['mariadb'] = @{ Exe = (Get-DbTool $c 'mariadbd', 'mysqld'); Args = "--defaults-file=`"$(P 'config/mariadb.ini')`""; Port = [int]$c.ports.db }
  if (-not $IsWin) { $w['mariadb'].Args += ' --user=root' }
  $w['redis'] = @{ Exe = (Join-Path (Get-RedisDir $c) 'redis-server.exe'); Args = "`"$(P 'config/redis.conf')`""; Port = [int]$c.ports.redis }
  $map = Get-PhpMap $c
  $sites = @(Get-Sites $c)
  $need = @($c.defaultPhp) + @($sites | Where-Object { $_.Type -notin 'node', 'app' } | ForEach-Object { $_.Php }) | Sort-Object -Unique
  foreach ($v in $need) {
    if (-not $map[$v]) { continue }
    $w["php-$v"] = @{
      Exe = (Join-Path $map[$v].Dir 'php-cgi.exe'); Args = "-b 127.0.0.1:$(Get-PhpPort $v) -c `"$(Join-Path $map[$v].Dir 'php.ini')`""; Port = (Get-PhpPort $v)
      # PHP reads php.ini only when it starts, so a changed file means a restart of PHP alone
      Sig = [IO.File]::ReadAllText((Join-Path $map[$v].Dir 'php.ini')).GetHashCode()
      Env = @{ PHP_FCGI_CHILDREN = 5; PHP_FCGI_MAX_REQUESTS = 0 }
    }
  }
  $w['nginx'] = @{ Exe = (Get-NginxExe $c); Args = (Get-NginxArgs $c) + ' -g "daemon off;"'; Port = [int]$c.ports.http }
  foreach ($s in $sites) {
    if ($s.Auto -and $s.Cmd -and $s.Port) { $w["app-$($s.Name)"] = @{ App = $s; Port = $s.Port; Exe = "$($s.Cmd)|$($s.Port)|$($s.Dir)" } }
  }
  $w
}

function Start-AppHidden($s) {
  $log = P "logs/app-$($s.Name).log"
  $e = @{ PORT = $s.Port }
  if ((Read-Config).https) { $e.NODE_EXTRA_CA_CERTS = Join-Path (Get-CaDir) 'ca.crt' }
  if ($IsWin) { Start-Hidden $env:ComSpec "/d /s /c `"$($s.Cmd) > `"$log`" 2>&1`"" $s.Dir $e }
  else { Start-Hidden '/bin/sh' "-c `"exec $($s.Cmd) > $log 2>&1`"" $s.Dir $e }
}
function Stop-Tree($process) {
  if (-not $process -or $process.HasExited) { return }
  if ($IsWin) { [void](Invoke-Native 'taskkill.exe' @('/PID', "$($process.Id)", '/T', '/F')) } else { $process.Kill($true) }
}
function Get-TreePids([int]$id) {
  $kids = @{}
  foreach ($p in (Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId)) {
    $k = [int]$p.ParentProcessId
    if (-not $kids[$k]) { $kids[$k] = New-Object Collections.ArrayList }
    [void]$kids[$k].Add([int]$p.ProcessId)
  }
  $seen = @{}; $q = New-Object Collections.Queue; $q.Enqueue($id)
  while ($q.Count) { $x = $q.Dequeue(); if ($seen[$x]) { continue }; $seen[$x] = 1; foreach ($y in $kids[$x]) { $q.Enqueue($y) } }
  $seen.Keys
}
# Find the port an app really opened: Node apps may pick their own, and Vite may listen on ::1 only
function Find-AppEndpoint([int]$processId, [int]$port, [bool]$anyPort) {
  if (-not $IsWin) {
    foreach ($ip in '127.0.0.1', '::1') { if (Test-Port $port $ip) { return @{ host = $(if ($ip -eq '::1') { '[::1]' } else { $ip }); port = $port } } }
    return $null
  }
  $ids = Get-TreePids $processId
  $rows = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -in $ids })
  $hit = @($rows | Where-Object { $_.LocalPort -eq $port })
  if (-not $hit.Count -and $anyPort) {
    $first = $rows | Where-Object { $_.LocalPort -notin 9229, 24678 } | Sort-Object LocalPort | Select-Object -First 1
    if ($first) { $hit = @($rows | Where-Object { $_.LocalPort -eq $first.LocalPort }) }
  }
  if (-not $hit.Count) { return $null }
  $v6only = -not ($hit | Where-Object { $_.LocalAddress -ne '::1' })
  @{ host = $(if ($v6only) { '[::1]' } else { '127.0.0.1' }); port = [int]$hit[0].LocalPort }
}
# Remember the app address; returns $true if Nginx has to reload
function Update-AppEndpoint([string]$name, $ep) {
  $c = Read-Config
  $changed = $false
  if ([int]$c.sites[$name].port -ne $ep.port) { Set-SiteOption $c $name @{ port = $ep.port }; Save-Config $c; $changed = $true }
  $old = (Read-AppState $name).host; if (-not $old) { $old = '127.0.0.1' }
  if ($old -ne $ep.host) { Save-Text (P "run/app-$name.json") ($ep | ConvertTo-Json); $changed = $true }
  if ($changed) { Write-NginxConfig $c }
  $changed
}

function Stop-Service2([string]$name, $st, $c) {
  if ($name -like 'app-*') { Stop-Tree $st.Proc; return }
  if ($name -eq 'nginx') {
    [void](Invoke-Native (Get-NginxExe $c) @('-p', (Fwd (P 'run/nginx')), '-c', (Fwd (P 'config/nginx/nginx.conf')), '-s', 'stop'))
    [void](Wait-Until { $st.Proc.HasExited } 5)
  }
  if ($name -eq 'mariadb') { Stop-Db $c $c.ports.db; [void](Wait-Until { $st.Proc.HasExited } 60) }
  Stop-Tree $st.Proc
}
function Stop-Leftovers($c) {
  if (Test-Port $c.ports.db) {
    $p = Get-Process -Name 'mariadbd*', 'mysqld*' -ErrorAction SilentlyContinue | Where-Object { Test-Ours $_ }
    if ($p) { Stop-Db $c $c.ports.db; [void](Wait-Until { -not (Test-Port $c.ports.db) } 60) }
  }
  Get-Process -Name 'nginx*', 'php-cgi*', 'redis-server*', 'mariadbd*', 'mysqld*' -ErrorAction SilentlyContinue |
    Where-Object { Test-Ours $_ } | Stop-Process -Force -ErrorAction SilentlyContinue
}

function Invoke-Supervisor {
  $script:IsSupervisor = $true
  Ensure-Dir (P 'run'); Ensure-Dir (P 'logs')
  $lock = Open-Lock
  if (-not $lock) { return }
  $stopFile = P 'run/stop.request'; $reloadFile = P 'run/reload.request'
  $state = @{}
  $c = $null
  try {
    Write-Log 'Supervisor started'
    Remove-Item $stopFile, $reloadFile -Force -ErrorAction SilentlyContinue
    $c = Read-Config
    Stop-Leftovers $c
    $job = Reset-Job
    Limit-Logs 10MB 1MB
    Write-AllConfig $c
    $wanted = Get-WantedServices $c
    $lastJson = ''
    $lastErr = ''
    while (-not (Test-Path $stopFile)) {
     # A transient error (a busy file...) must not take the services down
     try {
      $reload = Test-Path $reloadFile
      if ($reload) { $c = Read-Config; $wanted = Get-WantedServices $c }

      foreach ($n in @($state.Keys)) {
        if (-not $wanted.Contains($n) -or $wanted[$n].Exe -ne $state[$n].Exe -or $wanted[$n].Sig -ne $state[$n].Sig) {
          if ($state[$n].Proc) {
            Write-Log "Stopping $n"; Stop-Service2 $n $state[$n] $c
            if ($n -like 'php-*') { $old = $state[$n].Port; [void](Wait-Until { -not (Test-Port $old) } 5) }
          }
          $state.Remove($n)
        }
      }

      foreach ($n in @($wanted.Keys)) {
        $w = $wanted[$n]
        if (-not $state[$n]) { $state[$n] = @{ Exe = $w.Exe; Sig = $w.Sig; Proc = $null; Fails = 0; Next = [DateTime]::MinValue; Error = ''; Port = $w.Port } }
        $st = $state[$n]
        if ($st.Proc -and -not $st.Proc.HasExited) {
          if ($st.Fails -and ((Get-Date) - $st.Started).TotalSeconds -gt 60) { $st.Fails = 0 }
          if ($w.App -and -not $st.Found) {
            $age = ((Get-Date) - $st.Started).TotalSeconds
            if ($age -lt 180) {
              $ep = Find-AppEndpoint $st.Proc.Id $w.Port ($age -gt 10)
              if ($ep) { $st.Found = $true; $st.Port = $ep.port; $w.Exe = "$($w.App.Cmd)|$($ep.port)|$($w.App.Dir)"; $st.Exe = $w.Exe; if (Update-AppEndpoint $w.App.Name $ep) { $reload = $true } }
            }
          }
          continue
        }
        if ($st.Proc) {
          Write-Log "$n exited (code $($st.Proc.ExitCode)), restarting"
          $st.Error = "exited with code $($st.Proc.ExitCode)"
          $st.Proc = $null; $st.Fails++; $st.Found = $false
          $st.Next = (Get-Date).AddSeconds([Math]::Min(60, [Math]::Pow(2, $st.Fails) - 1))
        }
        if ((Get-Date) -lt $st.Next) { continue }
        $owner = Get-ForeignPortOwner $w.Port
        if ($owner -and -not $w.App) {
          if ($st.Error -notlike "*$owner*") { Write-Log "${n}: port $($w.Port) is in use by $owner" }
          $st.Error = "port $($w.Port) is in use by $owner"; $st.Next = (Get-Date).AddSeconds(10); continue
        }
        try {
          $st.Proc = if ($w.App) { Start-AppHidden $w.App } else { Start-Hidden $w.Exe $w.Args (Split-Path $w.Exe) $w.Env }
          $st.Started = Get-Date
          Write-Log "Started $n (PID $($st.Proc.Id))"
        } catch { $st.Error = $_.Exception.Message; $st.Next = (Get-Date).AddSeconds(30); Write-Log "${n}: $($st.Error)" }
      }

      $job = Step-Job $job

      if ($reload) {
        if ($state['nginx'].Proc -and -not $state['nginx'].Proc.HasExited) {
          $r = Invoke-Native (Get-NginxExe $c) @('-p', (Fwd (P 'run/nginx')), '-c', (Fwd (P 'config/nginx/nginx.conf')), '-s', 'reload')
          if ($LASTEXITCODE -ne 0) { Write-Log "Nginx could not reload: $r"; Stop-Service2 'nginx' $state['nginx'] $c; $state.Remove('nginx') }
        }
        Remove-Item $reloadFile -Force -ErrorAction SilentlyContinue
      }

      $snap = [ordered]@{}
      foreach ($n in $wanted.Keys) { $s = $state[$n]; if ($s) { $snap[$n] = @{ port = $s.Port; error = $s.Error; pid = $(if ($s.Proc -and -not $s.Proc.HasExited) { $s.Proc.Id } else { 0 }) } } }
      $json = $snap | ConvertTo-Json
      if ($json -ne $lastJson) { Save-Text (P 'run/status.json') $json; $lastJson = $json }
     } catch {
      $m = "$($_.Exception.Message) $($_.ScriptStackTrace)"
      if ($m -ne $lastErr) { Write-Log "ERROR: $m"; $lastErr = $m }
     }
      Start-Sleep -Milliseconds 800
    }
  } catch { Write-Log "ERROR: $($_.Exception.Message) $($_.ScriptStackTrace)" }
  finally {
    foreach ($n in @($state.Keys | Sort-Object { $_ -eq 'mariadb' })) {
      if ($state[$n].Proc) { try { Stop-Service2 $n $state[$n] $c } catch { Write-Log "Stopping ${n}: $($_.Exception.Message)" } }
    }
    Remove-Item $stopFile, $reloadFile, (P 'run/status.json') -Force -ErrorAction SilentlyContinue
    Write-Log 'Supervisor stopped'
    $lock.Close()
  }
}

# ---------------------------------------------------------------- jobs: what the page http://initdev.test asks for
# The page writes run/job.request. Only the commands below can be asked for, and every value is checked again here.
# One job at a time: run/job.json says how it goes, run/job.log is what the command prints.

function Get-JobArgs($r) {
  $name = [string]$r.name
  if ([string]$r.what -ne 'sync') { Test-SiteName $name; if ($name.Length -gt 60) { Fail 'The name is too long' } }
  $php = [string]$r.php
  if ($php -and $php -notmatch '^\d{1,2}\.\d{1,2}$') { Fail 'Wrong PHP version' }
  $locale = [string]$r.locale
  if ($locale -and $locale -notmatch '^[a-z]{2,3}(_[A-Za-z]{2,12}){0,2}$') { Fail 'Wrong language' }
  $port = [int]$r.port
  $opt = @($(if ($php) { "--php=$php" }), $(if ($r.redis) { '--redis' }) | Where-Object { $_ })
  switch ([string]$r.what) {
    'wordpress' { return @('wp', $name) + $opt + @($(if ($locale) { "--locale=$locale" }) | Where-Object { $_ }) }
    'laravel' { return @('laravel', $name) + $opt }
    'php' { return @('new', $name) + @($opt | Where-Object { $_ -ne '--redis' }) + @($(if ($r.db) { '--db' }) | Where-Object { $_ }) }
    'app' { if ($port -lt 1 -or $port -gt 65535) { Fail 'Wrong port' }; return @('app', $name, "--port=$port") }
    'use-php' { if (-not $php) { Fail 'Wrong PHP version' }; return @('use', 'php', $php, $name) }
    'remove' { return @('remove', $name, '--yes') + @($(if ($r.db) { '--db' }) | Where-Object { $_ }) }
    'sync' { return @('sync') }
  }
  Fail 'Unknown request'
}
function Save-Job($job, $code) {
  $now = [int64]([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalSeconds
  Save-Text (P 'run/job.json') ([ordered]@{ id = $job.Id; what = $job.What; name = $job.Name; code = $code; time = $now } | ConvertTo-Json)
}
# After a restart nothing of an earlier job is left running
function Reset-Job {
  Remove-Item (P 'run/job.request') -Force -ErrorAction SilentlyContinue
  try { $old = [IO.File]::ReadAllText((P 'run/job.json'), $Utf8) | ConvertFrom-Json; if ($null -eq $old.code) { Save-Job @{ Id = $old.id; What = $old.what; Name = $old.name } -1 } } catch { $null = $_ }
  $null
}
function Step-Job($job) {
  if ($job) {
    if (-not $job.Proc.HasExited) { return $job }
    Write-Log "Job $($job.What) $($job.Name) ended (code $($job.Proc.ExitCode))"
    Save-Job $job $job.Proc.ExitCode
    return $null
  }
  $f = P 'run/job.request'
  if (-not (Test-Path $f)) { return $null }
  $log = P 'run/job.log'
  $new = @{ Id = ''; What = ''; Name = '' }
  try {
    $r = [IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json
    Remove-Item $f -Force
    $new = @{ Id = [string]$r.id; What = [string]$r.what; Name = [string]$r.name }
    Save-Text $log ''
    $argv = (Get-JobArgs $r) -join ' '   # checked above: no spaces, no quotes
    Write-Log "Job from the home page: dev $argv"
    $ps = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$Self`" $argv"
    $e = @{ INITDEV_JOB = 1 }
    # Composer needs a folder of its own, and may not be told where the one of the user is
    if (-not $env:APPDATA -and -not $env:COMPOSER_HOME) { $e.COMPOSER_HOME = P 'tmp/composer' }
    $new.Proc = if ($IsWin) { Start-Hidden $env:ComSpec "/d /s /c `"powershell.exe $ps > `"$log`" 2>&1 < NUL`"" $Root $e }
      else { Start-Hidden '/bin/sh' "-c `"exec $([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -NoProfile -NonInteractive -File $Self $argv > $log 2>&1 < /dev/null`"" $Root $e }
    Save-Job $new $null
    return $new
  } catch {
    Remove-Item $f -Force -ErrorAction SilentlyContinue
    Write-Log "Job: $($_.Exception.Message)"
    try { Save-Text $log $_.Exception.Message; Save-Job $new 1 } catch { $null = $_ }
    return $null
  }
}

function Start-All {
  $c = Read-Config
  if (Test-Running) { Say 'InitDev is already running.'; Show-Status; return }
  if ($IsWin) {
    $me = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    if ($me.IsInRole('Administrators')) { Warn 'This window is running as administrator. A normal PowerShell window is recommended.' }
  }
  $busy = @()
  foreach ($p in @($c.ports.http, $c.ports.db, $c.ports.redis) + $(if ($c.https) { $c.ports.https })) { $o = Get-ForeignPortOwner $p; if ($o) { $busy += "port ${p}: $o" } }
  if ($busy) { Fail "Another program is using a port InitDev needs. Close it first:`n  $($busy -join "`n  ")" }
  Write-AllConfig $c
  Test-NginxConfig $c
  Remove-Item (P 'run/status.json') -Force -ErrorAction SilentlyContinue
  # Its own folder, not the current one: Windows does not let you delete a folder a program was started in
  if ($IsWin) { Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $Root -ArgumentList "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$Self`" __supervise" }
  else { [void](Start-Hidden ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) "-NoProfile -File $Self __supervise" $Root) }
  [void](Wait-Until { (Test-Path (P 'run/status.json')) -and (Test-Port $c.ports.db) -and (Test-Port $c.ports.http) -and (Test-Port $c.ports.redis) -and (Test-Port (Get-PhpPort $c.defaultPhp)) } 45)
  Show-Status
}
function Stop-All {
  if (-not (Test-Running)) { Stop-Leftovers (Read-Config); Say 'InitDev is stopped.'; return }
  Save-Text (P 'run/stop.request') '1'
  if (Wait-Until { -not (Test-Running) } 80) { Say 'InitDev stopped.' }
  else { Fail 'Still not stopped after 80 seconds. See logs\initdev.log' }
}
# Regenerate the configuration and apply it right away if running
function Sync-All($c, [switch]$Hosts) {
  Write-AllConfig $c
  Test-NginxConfig $c
  if ($Hosts) { Update-Hosts $c }
  Request-Reload
}
function Request-Reload {
  if (Test-Running) {
    Save-Text (P 'run/reload.request') '1'
    if (-not (Wait-Until { -not (Test-Path (P 'run/reload.request')) } 70)) { Warn 'InitDev is taking unusually long to reload, see logs\initdev.log' }
  }
}

function Show-Status {
  $c = Read-Config
  if (-not (Test-Running)) { Say 'InitDev is OFF. Start it with: dev start'; return }
  $f = P 'run/status.json'
  $s = if (Test-Path $f) { ConvertTo-Hash ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) } else { @{} }
  $bad = $false
  foreach ($n in ($s.Keys | Sort-Object)) {
    $up = $s[$n].pid -and ((Test-Port $s[$n].port) -or (Test-Port $s[$n].port '::1'))
    $line = '  {0,-20} port {1,-6}' -f $n, $s[$n].port
    if ($up) { Write-Host "$line running" -ForegroundColor Green }
    else { $bad = $true; Write-Host "$line NOT RUNNING  $($s[$n].error)" -ForegroundColor Red }
  }
  if ($bad) { Say '  Details: dev logs' }
  Say "  Default PHP: $($c.defaultPhp) | MariaDB: $($c.mariadb) | Nginx: $($c.nginx)"
}

# ---------------------------------------------------------------- admin rights: hosts, autostart

function Get-HostsPath { if ($env:INITDEV_HOSTS) { $env:INITDEV_HOSTS } else { "$env:SystemRoot\System32\drivers\etc\hosts" } }
function Get-HostsText($c) {
  $old = [IO.File]::ReadAllText((Get-HostsPath), $Latin1)
  $clean = [regex]::Replace($old, '(?ms)^# InitDev BEGIN.*?^# InitDev END[^\r\n]*(\r?\n)?', '')
  $names = @(@(Get-Sites $c | ForEach-Object Host) + @(Get-PageNames $c | ForEach-Object { "$_.test" }) | ForEach-Object { "127.0.0.1`t$_" })
  if (-not $names.Count) { return @{ Old = $old; New = $clean } }
  if ($clean.Length -and -not $clean.EndsWith("`n")) { $clean += "`r`n" }
  @{ Old = $old; New = $clean + "# InitDev BEGIN`r`n" + ($names -join "`r`n") + "`r`n# InitDev END`r`n" }
}
function Update-Hosts($c) {
  $h = Get-HostsText $c
  if ($h.Old -ceq $h.New) { return }
  if ($env:INITDEV_HOSTS) { Write-HostsFile $c } else { Invoke-Admin 'hosts' 'add the .test domains to the hosts file' }
  $h = Get-HostsText $c
  if ($h.Old -cne $h.New) { Warn 'The hosts file was not changed, so new .test addresses do not open yet. Run: dev sync' }
}
function Write-HostsFile($c) {
  $f = Get-HostsPath
  $bak = P 'backup/hosts.orig'
  Ensure-Dir (P 'backup')
  if (-not (Test-Path $bak)) { Copy-Item $f $bak }
  [IO.File]::WriteAllText($f, (Get-HostsText $c).New, $Latin1)
}
function Invoke-Admin([string]$ops, [string]$why) {
  Say "  Windows will ask for administrator rights to $why."
  $argv = "-NoProfile -ExecutionPolicy Bypass -File `"$Self`" __admin $ops `"$env:USERDOMAIN\$env:USERNAME`""
  try {
    # Started with Windows, InitDev lives in a background session, where no question can appear
    if ($env:INITDEV_JOB -and [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) { Invoke-OnDesktop "__elevate $ops"; return }
    $p = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ArgumentList $argv
    if ($p.ExitCode -ne 0) { Warn "That did not work. See logs\initdev.log" }
  } catch { Warn "Declined, so this step was skipped. Run it later with: dev sync or dev autostart on" }
}
# Runs one of our commands on the desktop of the signed-in user, with normal rights, through a task that exists
# only for that moment. The command then asks for administrator rights in the usual way.
function Invoke-OnDesktop([string]$command) {
  $name = "InitDev request $PID"
  try {
    $a = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Self`" $command"
    $pr = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::FromMinutes(5))
    [void](Register-ScheduledTask -TaskName $name -Action $a -Principal $pr -Settings $set -Force)
    Start-ScheduledTask -TaskName $name
    [void](Wait-Until { (Get-ScheduledTask -TaskName $name).State -eq 'Running' } 5)
    [void](Wait-Until { (Get-ScheduledTask -TaskName $name).State -ne 'Running' } 150)
  } catch { Write-Log "Desktop request: $($_.Exception.Message)"; Warn 'Windows could not ask from here. Run in PowerShell: dev sync' }
  finally { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue }
}
function Invoke-AdminOps([string]$ops, [string]$user) {
  try {
    foreach ($op in $ops.Split(',')) {
      if ($op -eq 'hosts') { Write-HostsFile (Read-Config) }
      if ($op -eq 'task-off') { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue }
      if ($op -eq 'task-on') {
        $psa = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Self`" __supervise"
        $t = New-ScheduledTaskTrigger -AtLogOn -User $user
        $s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)
        try {
          # S4U runs in a background session, so no window can ever appear
          $pr = New-ScheduledTaskPrincipal -UserId $user -LogonType S4U -RunLevel Limited
          [void](Register-ScheduledTask -TaskName $TaskName -Trigger $t -Settings $s -Principal $pr -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $psa) -Force)
        } catch {
          Write-Log "S4U is not available ($($_.Exception.Message)), falling back to conhost --headless"
          $pr = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
          [void](Register-ScheduledTask -TaskName $TaskName -Trigger $t -Settings $s -Principal $pr -Action (New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe $psa") -Force)
        }
      }
    }
    exit 0
  } catch { Write-Log "Admin step ($ops): $($_.Exception.Message)"; exit 1 }
}
function Test-Autostart { [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) }

function Invoke-Autostart([string]$what, [string]$site) {
  $c = Read-Config
  if ($what -notin 'on', 'off') {
    Say "Start with Windows: $(if (Test-Autostart) { 'ON' } else { 'OFF' })"
    foreach ($s in (Get-Sites $c | Where-Object Auto)) { Say "  Background app: $($s.Name)  ($($s.Cmd))" }
    return
  }
  if ($site) {
    $s = Find-Site $c $site
    if ($s.Type -notin 'node', 'app') { Fail "$site is not a Node/Python app. Nginx already serves it." }
    if (-not $s.Cmd) { Fail "No start command known for $site. Set one with: dev node $site --cmd `"npm run dev`"" }
    Set-SiteOption $c $s.Name @{ autostart = ($what -eq 'on') }
    Save-Config $c; Request-Reload
    Ok "Run $site in the background: $what"
    return
  }
  Invoke-Admin "task-$what" 'change the start-with-Windows setting'
  Say "Start with Windows: $(if (Test-Autostart) { 'ON' } else { 'OFF' })"
}

# ---------------------------------------------------------------- downloads

function Get-File([string]$url, [string]$dest, [string]$sha256) {
  Ensure-Dir (Split-Path $dest)
  $tmp = "$dest.part"
  if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
    & curl.exe -fL --retry 3 --progress-bar -A "InitDev/$Version" -o $tmp $url
    if ($LASTEXITCODE -ne 0) { Fail "Could not download $url" }
  } else { Invoke-WebRequest $url -OutFile $tmp -UseBasicParsing -UserAgent "InitDev/$Version" }
  if ($sha256) {
    if ((Get-FileHash $tmp -Algorithm SHA256).Hash -ne $sha256) { Remove-Item $tmp -Force; Fail "SHA-256 mismatch in the downloaded file: $url" }
  }
  Move-Item $tmp $dest -Force
}
function Get-Web([string]$url) { (Invoke-WebRequest $url -UseBasicParsing -UserAgent "InitDev/$Version" -TimeoutSec 60).Content }
function Get-Json([string]$url) { $t = Get-Web $url; if ($t -is [byte[]]) { $t = $Utf8.GetString($t) }; $t | ConvertFrom-Json }

function Expand-Zip([string]$zip, [string]$dest) {
  # Extract to a temporary folder, then rename, so an interruption never leaves a partial install
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $tmp = P "tmp/unzip-$PID"
  if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
  [IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
  $top = @(Get-ChildItem $tmp)
  $src = if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $top[0].FullName } else { $tmp }
  Ensure-Dir (Split-Path $dest)
  Move-Item $src $dest
  if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
  Remove-Item $zip -Force
}
function Install-Zip([string]$url, [string]$dest, [string]$sha256) {
  if (Test-Path $dest) { Ok "Already installed: $(Split-Path $dest -Leaf)"; return }
  $zip = P "tmp/$(Split-Path $dest -Leaf).zip"
  Say "  Downloading $url"
  Get-File $url $zip $sha256
  Expand-Zip $zip $dest
  Ok "Installed $(Split-Path $dest -Leaf)"
}

function Install-Php([string]$minor, [bool]$rc) {
  $kind = if ($rc) { 'qa' } else { 'releases' }
  $json = $null
  foreach ($base in "https://windows.php.net/downloads/$kind", "https://downloads.php.net/~windows/$kind") {
    try { $json = Get-Json "$base/releases.json"; break } catch { $err = $_.Exception.Message }
  }
  if (-not $json) { Fail "Could not read the PHP release list: $err" }
  $all = @($json.PSObject.Properties | Where-Object { $_.Name -match '^\d+\.\d+$' } | Sort-Object { Compare-Ver $_.Name })
  $r = if ($minor) { $all | Where-Object { $_.Name -eq $minor } } else { $all | Select-Object -Last 1 }
  if (-not $r) { Fail "PHP $minor is not offered by the PHP site. Available: $(($all | ForEach-Object Name) -join ', ')" }
  $b = $r.Value.PSObject.Properties | Where-Object { $_.Name -match '^nts-v[cs]\d+-x64$' } | Select-Object -First 1
  if (-not $b) { Fail "PHP $($r.Name) has no NTS x64 build" }
  $file = $b.Value.zip.path
  Install-Zip "$base/$file" (P "bin/php/$($file -replace '\.zip$', '')") $b.Value.zip.sha256
  $r.Name
}
function Get-MariaDbRelease([string]$want) {
  $api = 'https://downloads.mariadb.org/rest-api/mariadb'
  if ($want -match '^\d+\.\d+\.\d+$') { $rel = Get-Json "$api/$want/" }
  else {
    if ($want -notmatch '^\d+\.\d+$') {
      $m = @((Get-Json "$api/").major_releases | Where-Object { $_.release_status -eq 'Stable' })
      if ($want -ne 'latest') { $m = @($m | Where-Object { $_.release_support_type -match 'Long' }) }
      $want = ($m | Sort-Object { Compare-Ver $_.release_id } | Select-Object -Last 1).release_id
    }
    $rel = Get-Json "$api/$want/latest/"
  }
  foreach ($v in ($rel.releases.PSObject.Properties | Sort-Object { Compare-Ver $_.Name } -Descending)) {
    $f = $v.Value.files | Where-Object { $_.file_name -match '^mariadb-[\d.]+-winx64\.zip$' } | Select-Object -First 1
    if ($f) { return @{ Name = ($f.file_name -replace '\.zip$', ''); Url = ($f.file_download_url -replace '^http:', 'https:'); Sha = $f.checksum.sha256sum } }
  }
  Fail "No Windows build found for MariaDB $want"
}
function Install-Nginx([string]$want) {
  $html = Get-Web 'https://nginx.org/en/download.html'
  $v = $want
  if (-not $v) {
    # Stable Nginx branches have an even minor number (1.28, 1.30...)
    $v = [regex]::Matches($html, 'nginx-(\d+\.\d+\.\d+)\.zip') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique |
      Where-Object { [int]$_.Split('.')[1] % 2 -eq 0 } | Sort-Object { Compare-Ver $_ } | Select-Object -Last 1
  }
  if (-not $v) { Fail 'Could not read the Nginx version from nginx.org' }
  Install-Zip "https://nginx.org/download/nginx-$v.zip" (P "bin/nginx/nginx-$v")
  "nginx-$v"
}
function Install-Tools([switch]$Force) {
  $t = P 'bin/tools'
  if ($Force -or -not (Test-Path "$t/composer.phar")) { Get-File 'https://getcomposer.org/download/latest-stable/composer.phar' (Join-Path $t 'composer.phar'); Ok 'Composer' }
  if ($Force -or -not (Test-Path "$t/wp-cli.phar")) { Get-File 'https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar' (Join-Path $t 'wp-cli.phar'); Ok 'WP-CLI' }
  if ($Force -or -not (Test-Path "$t/cacert.pem")) { Get-File 'https://curl.se/ca/cacert.pem' (Join-Path $t 'cacert.pem'); Ok 'Root certificates (cacert.pem)' }
}

# PHP and MariaDB need a recent Visual C++ Runtime
function Test-PhpRuns($m) {
  $out = Invoke-Native (Join-Path $m.Dir 'php.exe') @('-n', '-v') -All
  ($LASTEXITCODE -eq 0) -and "$out" -match '^PHP ' -and "$out" -notmatch 'not compatible'
}
function Repair-VcRuntime($c) {
  $bad = @((Get-PhpMap $c).Values | Where-Object { -not (Test-PhpRuns $_) })
  if (-not $bad.Count) { return }
  Say '  The latest Microsoft Visual C++ Runtime is required, installing it.'
  $f = P 'tmp/vc_redist.x64.exe'
  Get-File 'https://aka.ms/vc14/vc_redist.x64.exe' $f
  $sig = Get-AuthenticodeSignature $f
  if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { Fail 'The Visual C++ Runtime installer has no valid Microsoft signature' }
  Start-Process $f -ArgumentList '/install', '/passive', '/norestart' -Wait
  foreach ($m in $bad) { if (Test-PhpRuns $m) { Ok "$($m.Name) works" } else { Warn "$($m.Name) still does not run. Try restarting Windows." } }
}

# ---------------------------------------------------------------- database

function Get-DbArgs([int]$port) { @('--no-defaults', '--protocol=tcp', '-h127.0.0.1', "-P$port", '-uroot', '--skip-ssl') }
function Invoke-Sql($c, [int]$port, [string]$sql) {
  $out = Invoke-Native (Get-DbTool $c 'mariadb', 'mysql') ((Get-DbArgs $port) + @('-N', '-B', '--default-character-set=utf8mb4', '-e', $sql))
  if ($LASTEXITCODE -ne 0) { Fail "MariaDB: $out" }
  $out
}
function Stop-Db($c, [int]$port) { [void](Invoke-Native (Get-DbTool $c 'mariadb-admin', 'mysqladmin') ((Get-DbArgs $port) + 'shutdown')) }
function Initialize-DbData($c) {
  $data = Get-DbData $c
  if (Test-Path (Join-Path $data 'mysql')) { return }
  Ensure-Dir (Split-Path $data)
  $out = Invoke-Native (Get-DbTool $c 'mariadb-install-db', 'mysql_install_db') @("--datadir=$data")
  if ($LASTEXITCODE -ne 0) { Fail "Could not initialize MariaDB:`n$($out -join "`n")" }
  Ok 'Database initialized'
}
# Run something that needs MariaDB: use the running server, or start one briefly on another port
function Use-Db($c, [scriptblock]$work) {
  if (Test-Running) { & $work ([int]$c.ports.db); return }
  $port = 33306
  Write-DbConfig $c
  $a = "--defaults-file=`"$(P 'config/mariadb.ini')`" --port=$port"
  if (-not $IsWin) { $a += ' --user=root --socket=/tmp/initdev-tmp.sock' }
  $exe = Get-DbTool $c 'mariadbd', 'mysqld'
  $p = Start-Hidden $exe $a (Split-Path $exe)
  try {
    if (-not (Wait-Until { $p.HasExited -or (Test-Port $port) } 60) -or $p.HasExited) { Fail 'MariaDB did not start. See logs\mariadb.log' }
    & $work $port
  } finally { if (-not $p.HasExited) { Stop-Db $c $port; if (-not $p.WaitForExit(60000)) { Stop-Tree $p } } }
}
function Get-UserDbs($c, [int]$port) { @(Invoke-Sql $c $port 'SHOW DATABASES' | Where-Object { $_ -and $_ -notin 'information_schema', 'performance_schema', 'mysql', 'sys', 'test' }) }
function New-Db($c, [int]$port, [string]$name) { [void](Invoke-Sql $c $port "CREATE DATABASE IF NOT EXISTS ``$name`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_520_ci") }
function Get-TableCount($c, [int]$port, [string]$name) { [int](Invoke-Sql $c $port "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$name'") }

function Export-Dbs($c, [int]$port, [string]$dir) {
  Ensure-Dir $dir
  foreach ($db in (Get-UserDbs $c $port)) { Export-Db $c $port $db (Join-Path $dir "$db.sql"); Ok $db }
}
function Export-Db($c, [int]$port, [string]$db, [string]$file) {
  $out = Invoke-Native (Get-DbTool $c 'mariadb-dump', 'mysqldump') ((Get-DbArgs $port) + @('--single-transaction', '--routines', '--triggers', '--events', '--hex-blob', '--default-character-set=utf8mb4', "--result-file=$file", $db))
  if ($LASTEXITCODE -ne 0) { Fail "Backup of $db failed: $out" }
}

# Make MySQL 8 dumps loadable in MariaDB. Only touches the schema, never the data rows.
function Convert-Dump([string]$src, [string]$dst) {
  $in = [IO.File]::OpenRead($src)
  if ($src -like '*.gz') { $in = New-Object IO.Compression.GZipStream $in, ([IO.Compression.CompressionMode]::Decompress) }
  $r = New-Object IO.StreamReader $in, $Latin1
  $use = ''
  $w = New-Object IO.StreamWriter $dst, $false, $Latin1
  $w.NewLine = "`n"
  try {
    while ($null -ne ($line = $r.ReadLine())) {
      # Data rows: keep every byte
      if ($line.StartsWith('INSERT ')) { $w.WriteLine($line); continue }
      if ($line.Contains('0900')) {
        $line = $line -replace 'utf8mb4_0900_(bin|as_cs)', 'utf8mb4_bin' -replace 'utf8mb4_(?:\w+_)?0900_\w+', 'utf8mb4_unicode_520_ci'
      }
      # The dump goes into the database that was asked for, not the one it names
      if ($line -match '^CREATE DATABASE .*;\s*$') { continue }
      if ($line -match '^USE `(.+)`;\s*$') {
        if ($use -and $use -ne $Matches[1]) { Fail "This file contains several databases ($use, $($Matches[1])...). Export them one by one." }
        $use = $Matches[1]; continue
      }
      if ($line -match '^SET @@(GLOBAL\.GTID_PURGED|SESSION\.SQL_LOG_BIN)') { continue }
      $w.WriteLine($line)
    }
  } finally { $r.Close(); $w.Close() }
}
function Import-Dump($c, [int]$port, [string]$file, [string]$db) {
  New-Db $c $port $db
  $tmp = P "tmp/import-$PID.sql"
  $err = P "tmp/import-$PID.err"
  Ensure-Dir (P 'tmp')
  try {
    Convert-Dump $file $tmp
    $a = (Get-DbArgs $port) + @('--binary-mode', '--default-character-set=utf8mb4', '--max-allowed-packet=256M', $db)
    $p = Start-Process (Get-DbTool $c 'mariadb', 'mysql') -ArgumentList $a -RedirectStandardInput $tmp -RedirectStandardError $err -NoNewWindow -PassThru
    $null = $p.Handle
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { Fail "Import into $db failed: $([IO.File]::ReadAllText($err))" }
  } finally { Remove-Item $tmp, $err -Force -ErrorAction SilentlyContinue }
}

function Invoke-Backup([string]$dest, $only) {
  $c = Read-Config
  if ($only -is [bool]) { Fail 'Usage: dev backup [folder] [--db=name]' }
  if (-not $dest) { $dest = P 'backup' }
  $stamp = '{0:yyyyMMdd-HHmmss}' -f (Get-Date)
  if ($only) {
    Ensure-Dir $dest
    $file = Join-Path (Resolve-Path $dest).ProviderPath "$only-$stamp.sql"
    Use-Db $c {
      param($port)
      if ((Get-UserDbs $c $port) -notcontains $only) { Fail "There is no database named '$only'. Available: $((Get-UserDbs $c $port) -join ', ')" }
      Export-Db $c $port $only $file
    }
    Ok $file
    return
  }
  $dir = Join-Path $dest "InitDev-$stamp"
  Step "Backing up databases to $dir"
  Use-Db $c { param($port) Export-Dbs $c $port $dir }
  Copy-Item (P 'config/initdev.json') $dir
  Say 'Done. The code in www is not part of this backup.'
}
function Invoke-Restore([string]$file, [string]$db, $o) {
  $usage = 'Usage: dev restore <file.sql|file.sql.gz> [database] [--force]   or: dev restore <file> <site> --url=https://old-address.com [--force]'
  if (-not $file -or -not (Test-Path $file)) { Fail $usage }
  $c = Read-Config
  $file = (Resolve-Path $file).ProviderPath
  if ($o.Contains('url')) { if (-not $db) { Fail $usage }; Restore-WpSite $c $file (Find-Site $c $db) ([string]$o.url) ([bool]$o.force); return }
  if (-not $db) { $db = (Split-Path $file -Leaf) -replace '(\.sql)?(\.gz)?$', '' }
  if ($db -notmatch '^[\w-]+$') { Fail "Invalid database name: $db. Add one: dev restore <file> <database>" }
  Use-Db $c {
    param($port)
    New-Db $c $port $db
    if ((Get-TableCount $c $port $db) -and -not $o.force) { Fail "Database $db already has tables. Add --force to import into it anyway." }
    Import-Dump $c $port $file $db
    Ok "$db ($(Get-TableCount $c $port $db) tables)"
  }
}
function Remove-Db($c, [int]$port, [string]$name) {
  [void](Invoke-Sql $c $port "DROP DATABASE ``$($name.Replace('`', '``'))``")
  # Its mark says nothing about a new database with the same name
  Remove-Item -LiteralPath (P "tmp/db-marks/$([Uri]::EscapeDataString($name.ToLowerInvariant())).json") -Force -ErrorAction SilentlyContinue
}
# Cached objects of one site, stored under "<name>:"
function Clear-SiteCache($c, [string]$name) {
  if (-not (Test-Port $c.ports.redis)) { return }
  $lua = "for _,k in ipairs(redis.call('keys',ARGV[1])) do redis.call('del',k) end"
  [void](Invoke-Native (Join-Path (Get-RedisDir $c) 'redis-cli.exe') @('-h', '127.0.0.1', '-p', "$($c.ports.redis)", 'eval', $lua, '0', "${name}:*"))
}

# Brings the database of a live WordPress site into a local site and changes its address
function Restore-WpSite($c, [string]$file, $s, [string]$url, [bool]$force) {
  Assert-Running
  $url = $url.TrimEnd('/')
  if ($url -notmatch '^https?://([^/\s:]+(?::\d+)?)(/\S*)?$') { Fail '--url is the address the site had before, for example --url=https://shop.com' }
  $rest = $Matches[1] + $Matches[2]
  if ($s.Type -ne 'wordpress') { Fail "--url works with WordPress sites, and $($s.Name) is a $($s.Type) site. Import without it: dev restore <file> <database>" }
  if (-not (Test-Path (Join-Path $s.Dir 'wp-config.php'))) { Fail "www\$($s.Name) has no wp-config.php" }
  $php = Get-PhpExe $c $s.Php
  $wp = Get-WpArgs $s
  $port = [int]$c.ports.db
  $stamp = '{0:yyyyMMdd-HHmmss}' -f (Get-Date)
  $keep = P "backup/$($s.Name)-before-restore-$stamp"

  $d = Get-SiteDb $c $s
  if (-not $d -or -not $d.Local -or $d.User -ne 'root' -or $d.Password -or $d.Name -notmatch '^[\w-]+$') {
    # Typical for files copied from the live server
    Say "wp-config.php of $($s.Name) has the database login of another server."
    if (-not (Ask-Yes "Change it to the InitDev database '$($s.Name)'? The original is kept in backup." $true)) { return }
    Ensure-Dir $keep
    Copy-Item -LiteralPath (Join-Path $s.Dir 'wp-config.php') $keep
    foreach ($x in @(@('DB_NAME', $s.Name), @('DB_USER', 'root'), @('DB_HOST', "127.0.0.1:$port"))) { Invoke-Live $php ($wp + @('config', 'set', $x[0], $x[1], '--type=constant')) }
    # Not with WP-CLI: Windows PowerShell drops empty arguments
    Set-WpPassword (Join-Path $s.Dir 'wp-config.php')
    $d = Get-SiteDb $c $s
    if (-not $d -or -not $d.Local -or $d.Password) { Fail 'Could not change wp-config.php. Set DB_NAME, DB_USER, DB_PASSWORD and DB_HOST yourself, then try again.' }
  }
  $db = $d.Name
  New-Db $c $port $db
  if (Get-TableCount $c $port $db) {
    if (-not $force) { Fail "Database $db already has tables. Add --force to replace it. InitDev backs it up first." }
    Ensure-Dir $keep
    Export-Db $c $port $db (Join-Path $keep "$db.sql")
    Ok "The current database is saved in $keep"
    Remove-Db $c $port $db
  }
  Step "Importing $(Split-Path $file -Leaf) into $db"
  Import-Dump $c $port $file $db
  Ok "$(Get-TableCount $c $port $db) tables"

  # Live sites often use another table prefix
  $tables = @(Invoke-Sql $c $port "SELECT table_name FROM information_schema.tables WHERE table_schema='$db'")
  $found = @($tables | Where-Object { $_ -match '^(.*)options$' -and $tables -contains "$($_ -replace 'options$', 'posts')" -and $tables -contains "$($_ -replace 'options$', 'postmeta')" } | ForEach-Object { $_ -replace 'options$', '' })
  if (-not $found.Count) { Fail "This file has no WordPress tables. It was imported into $db, but no address was changed." }
  $prefix = "$(@(Invoke-Native $php ($wp + @('config', 'get', 'table_prefix', '--type=variable')))[-1])"
  if ($found -notcontains $prefix) {
    $prefix = $found | Sort-Object Length | Select-Object -First 1
    Invoke-Live $php ($wp + @('config', 'set', 'table_prefix', $prefix, '--type=variable'))
  }

  Step "Changing $url to $($s.Url)"
  $was = "$(Invoke-Sql $c $port "SELECT option_value FROM ``$db``.``${prefix}options`` WHERE option_name='home'")".TrimEnd('/')
  # http and https, with and without www: old content usually has a mix
  $alt = if ($rest -match '^www\.') { $rest.Substring(4) } else { "www.$rest" }
  Update-WpUrls $php $wp @("https://$rest", "http://$rest", "https://$alt", "http://$alt") $s.Url
  Clear-SiteCache $c $s.Name
  $now = "$(Invoke-Sql $c $port "SELECT option_value FROM ``$db``.``${prefix}options`` WHERE option_name='home'")".TrimEnd('/')
  if ($now -ne $s.Url) { Fail "The database was imported, but its address is $was, not $url. Run it again with: --url=$was --force" }
  Ok $s.Url
  Say '  Log in with an account of the old site. Forgot the password? In the site folder: wp user update <login> --user_pass=<new>'
  Say '  This command moves the database only. Copy wp-content from the old site yourself.'
}
function Set-WpPassword([string]$file) {
  $t = [IO.File]::ReadAllText($file, $Latin1)
  $n = [regex]::Replace($t, "(?m)^(\s*define\(\s*['`"]DB_PASSWORD['`"]\s*,\s*)(?:'(?:[^'\\]|\\.)*'|`"(?:[^`"\\]|\\.)*`")", "`$1''")
  [IO.File]::WriteAllText($file, $n, $Latin1)
}

# ---------------------------------------------------------------- commands: db, ai

# A site or database name -> the database
function Resolve-Db($c, [string]$name) {
  $s = Get-Sites $c | Where-Object { $_.Name -eq ($name -replace '\.test$', '') }
  if ($s) { $d = Get-SiteDb $c $s; if ($d -and $d.Local) { return $d.Name } }
  $name
}
# Runs core/db/cli.php or core/log/cli.php and shows what it says
function Invoke-PageTool($c, [string]$page, [string[]]$argv, $o) {
  if ($o.json) { $argv += '--json' }
  # PHP runs in UTC by default, dates are shown in the time of this computer
  $env:INITDEV_UTC_OFFSET = [string][int][TimeZoneInfo]::Local.GetUtcOffset([DateTime]::Now).TotalMinutes
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  # stderr is kept apart, so that --json stays valid JSON
  $err = P "tmp/$page-$PID.err"
  $said = $null
  $color = @{ FATAL = 'Red'; ERROR = 'Red'; WARNING = 'Yellow'; NOTICE = 'Cyan'; DEPRECATED = 'Cyan'; INFO = 'Green' }
  try {
    & (Get-PhpExe $c) (P "core/$page/cli.php") @argv 2>$err | ForEach-Object {
      if ($_ -cmatch '^ERROR: (.*)') { $said = $Matches[1] }
      elseif ($page -eq 'log' -and -not $o.json -and $_ -cmatch '^(FATAL|ERROR|WARNING|NOTICE|DEPRECATED|INFO) ') { Write-Host $_ -ForegroundColor $color[$Matches[1]] }
      else { [Console]::Out.WriteLine($_) }
    }
  } finally { $ErrorActionPreference = $old }
  $code = $LASTEXITCODE
  $text = if ($said) { $said } elseif (Test-Path $err) { (@(Get-Content -LiteralPath $err -Encoding UTF8) -join "`n").Trim() }
  Remove-Item $err -Force -ErrorAction SilentlyContinue
  if ($code -ne 0) { Fail $(if ($text) { $text } else { "Command failed (exit code $code)" }) }
}
function Invoke-Db([string]$what, [string]$a, [string]$b, $o) {
  $usage = @"
Usage:
  dev db [name]                    MariaDB command line
  dev db <name> "SELECT ..."       run a query, or --file=query.sql
  dev db open                      the database page (http://db.test)
  dev db tables [name]             tables with real row counts and sizes
  dev db mark <name>               remember the structure and row counts...
  dev db diff <name>               ...and show what changed since
  dev db check <name>              autoload size, orphaned rows, missing keys...
  dev db slow [name]               slow queries: on [seconds] | off | clear
"@
  if ($what -eq 'open') { Open-Page 'db'; return }
  Assert-Running
  $c = Read-Config
  switch ($what) {
    'tables' { Invoke-PageTool $c 'db' $(if ($a) { @('tables', (Resolve-Db $c $a)) } else { @('list') }) $o; return }
    { $_ -in 'mark', 'diff', 'check' } { if (-not $a) { Fail $usage }; Invoke-PageTool $c 'db' @($what, (Resolve-Db $c $a)) $o; return }
    'slow' {
      $argv = @('slow')
      if ($a) { $argv += $(if ($a -in 'on', 'off', 'clear') { $a } else { Resolve-Db $c $a }) }
      if ($b) { $argv += $b }
      Invoke-PageTool $c 'db' $argv $o; return
    }
    'help' { Say $usage; return }
  }
  $db = if ($what) { Resolve-Db $c $what }
  if ($a -or $o.file) {
    # Through a file: Windows PowerShell loses the double quotes in arguments
    $f = P "tmp/query-$PID.sql"
    try {
      Save-Text $f $(if ($o.file) { [IO.File]::ReadAllText((Resolve-Path $o.file).ProviderPath, $Utf8) } else { $a })
      Invoke-PageTool $c 'db' @('query', $db, $f) $o
    } finally { Remove-Item $f -Force -ErrorAction SilentlyContinue }
    return
  }
  & (Get-DbTool $c 'mariadb', 'mysql') ((Get-DbArgs $c.ports.db) + @($db | Where-Object { $_ }))
}

$AiBegin = '<!-- InitDev BEGIN: written by "dev ai", run it again to refresh this part -->'
$AiEnd = '<!-- InitDev END -->'
function Get-AiGuide {
  @"
$AiBegin
# Local environment: InitDev

This computer runs InitDev: Nginx, PHP, MariaDB and Redis on Windows, controlled with the ``dev`` command.

- Every folder in ``$(P 'www')`` is served at ``http://<folder>.test``. Do not start a web server for PHP, Laravel or WordPress projects.
- MariaDB: host ``127.0.0.1``, port ``$((Read-Config).ports.db)``, user ``root``, empty password. Redis: ``127.0.0.1:$((Read-Config).ports.redis)``.
- Nginx does not read ``.htaccess``. Put rules in ``$(P 'config\nginx\custom')\<site>.conf``, then run ``dev sync``.

| Command | Use it to |
|---|---|
| ``dev status`` / ``dev list`` | see the services / the sites and their PHP versions |
| ``dev logs <site> --level=warning`` | read the errors of a site, newest first, with PHP, Nginx and WordPress or Laravel together. ``--json`` for JSON |
| ``dev logs <site> --since=2m`` | check that a fix worked: open the page again, then look for new errors |
| ``dev db <site> "SELECT ..."`` | run SQL. ``--file=query.sql`` for longer queries, ``--json`` for JSON |
| ``dev db tables <site>`` | list tables with real row counts and sizes |
| ``dev db mark <site>``, later ``dev db diff <site>`` | check exactly what a migration changed |
| ``dev db check <site>`` | large autoload, expired transients, orphaned rows, missing keys, old utf8 |
| ``dev db slow on``, later ``dev db slow <site>`` | find slow queries. Finish with ``dev db slow off`` |
| ``dev backup --db=<database>`` | export a database before risky changes |
| ``dev php`` / ``dev use php 8.4 <site>`` | see PHP settings / change the PHP version of a site |

- ``php``, ``composer`` and ``wp`` use the default PHP version. ``dev list`` shows which version a site uses.
- Email sent with PHP ``mail()`` is not delivered. It is shown at ``$(Get-PageUrl (Read-Config) 'mail')``.
- Ask the user before running ``dev remove``, ``dev clean``, ``dev logs clear``, ``dev restore --force``, ``dev update`` or ``dev use mariadb``, and before SQL that deletes data.
- ``dev help`` lists every command.
$AiEnd
"@.Replace("`r`n", "`n")
}
# CLAUDE.md in www: Claude Code reads it in every project below
function Invoke-Ai($o) {
  $text = Get-AiGuide
  if ($o.print) { Say $text; return }
  $f = P 'www/CLAUDE.md'
  if (Test-Path $f) {
    $old = [IO.File]::ReadAllText($f, $Utf8)
    $i = $old.IndexOf('<!-- InitDev BEGIN'); $j = $old.IndexOf($AiEnd)
    if ($i -ge 0 -and $j -gt $i) { $text = $old.Substring(0, $i) + $text + $old.Substring($j + $AiEnd.Length) }
    else {
      if (-not (Ask-Yes "www\CLAUDE.md already exists. Add the InitDev part at the end?" $true)) { return }
      $text = $old.TrimEnd() + "`n`n" + $text + "`n"
    }
  } else { $text += "`n" }
  Save-Text $f $text
  Ok $f
  Say '  Claude Code reads it in every project inside www.'
  Say '  For projects elsewhere or other assistants, copy the text of: dev ai --print'
}

# ---------------------------------------------------------------- commands: remove, clean

function Test-Link([string]$path) { [bool]([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) }

function Remove-Site([string]$name, $o) {
  if (-not $name) { Fail 'Usage: dev remove <name> [--db] [--yes]' }
  $c = Read-Config
  $name = $name -replace '\.test$', ''
  $s = Get-Sites $c | Where-Object { $_.Name -eq $name }
  $d = if ($s) { Get-SiteDb $c $s } else { @{ Name = $name; Local = $true } }
  $dbs = @(Use-Db $c { param($port) Get-UserDbs $c $port })
  $db = if ($d -and $d.Local -and $dbs -contains $d.Name) { $d.Name }
  # The folder may be gone already, with its database or settings left behind
  if (-not $s -and -not $db -and -not $c.sites[$name]) { Fail "No site named '$name'. See the list: dev list" }
  if ($s) { $name = $s.Name }

  $folder = if ($s -and (Split-Path $s.Dir) -eq (P 'www')) { $s.Dir }
  $link = $folder -and (Test-Link $folder)
  if ($folder -and -not $link -and "$(Fwd (Get-Location).ProviderPath)/".StartsWith("$(Fwd $folder)/", [StringComparison]::OrdinalIgnoreCase)) { Fail "This window is inside www\$name. Go to another folder first, for example: cd $Root" }
  if ($o.db -and $db -and $s) {
    foreach ($x in (Get-Sites $c | Where-Object { $_.Name -ne $name -and $_.Type -in 'wordpress', 'laravel' })) {
      $e = Get-SiteDb $c $x
      if ($e -and $e.Local -and $e.Name -eq $db) { Fail "The site $($x.Name) also uses the database $db. Remove $name without --db." }
    }
  }
  $keep = P ('backup/removed-{0}-{1:yyyyMMdd-HHmmss}' -f $name, (Get-Date))

  Say "Remove $name.test:"
  if ($link) { Say "  folder    the link www\$(Split-Path $folder -Leaf) is deleted, the folder it points to is not touched" }
  elseif ($folder) { Say "  folder    www\$(Split-Path $folder -Leaf) moves to backup" }
  elseif ($s) { Say "  folder    $($s.Dir) is not touched, only the link to it is removed" }
  if ($db -and $o.db) { Say "  database  $db is exported to backup, then deleted" }
  elseif ($db) { Say "  database  $db is kept. To delete it too, add --db" }
  elseif ($o.db) { Say '  database  none found' }
  if (-not $o.yes -and -not (Ask-Yes 'Continue?' $false)) { return }

  Ensure-Dir $keep
  if ($db -and $o.db) { Use-Db $c { param($port) Export-Db $c $port $db (Join-Path $keep "$db.sql") } }
  $opts = $c.sites[$name]
  if ($opts) { $c.sites.Remove($name); Save-Config $c }
  if ($s -and $s.Auto) { Request-Reload }   # stops the app, which would keep its folder busy
  if ($link) { [IO.Directory]::Delete($folder) }
  elseif ($folder) {
    $script:MoveError = ''
    if (-not (Wait-Until { try { [IO.Directory]::Move($folder, (Join-Path $keep (Split-Path $folder -Leaf))); $true } catch { $script:MoveError = $_.Exception.GetBaseException().Message; $false } } 4)) {
      if ($opts) { $c.sites[$name] = $opts; Save-Config $c; Request-Reload }
      if (-not (Get-ChildItem $keep)) { Remove-Item $keep }
      Fail "Nothing was removed: the folder www\$name could not be moved. Close the editor, terminal or app that uses it and try again.`n$($script:MoveError)"
    }
  }
  if ($db -and $o.db) { Use-Db $c { param($port) Remove-Db $c $port $db } }
  $conf = P "config/nginx/custom/$name.conf"
  if (Test-Path $conf) { Move-Item -LiteralPath $conf (Join-Path $keep "nginx-$name.conf") }
  Remove-Item (P "logs/app-$name.log"), (P "run/app-$name.json") -Force -ErrorAction SilentlyContinue
  Clear-SiteCache $c $name
  Sync-All $c -Hosts
  if (Get-ChildItem $keep -Force) {
    Ok "$name was removed. Everything is still in $keep"
    Say '  To free the space, delete that folder or run: dev clean'
  } else { Remove-Item $keep; Ok "$name was removed" }
}

# Keeps the end of logs that became too large. Safe while a service writes to them.
function Limit-Logs([int64]$max, [int]$tail) {
  foreach ($f in (Get-ChildItem (P 'logs') -Filter *.log -File)) {
    # An app holds its log open at a fixed position, so its log can only be cut while it is off
    if ($f.Length -le $max -or ($f.Name -like 'app-*' -and -not $script:IsSupervisor)) { continue }
    try {
      $fs = New-Object IO.FileStream $f.FullName, 'Open', 'ReadWrite', 'ReadWrite, Delete'
      try {
        $buf = New-Object byte[] $tail
        [void]$fs.Seek(-$tail, 'End')
        $n = $fs.Read($buf, 0, $tail)
        $at = [Array]::IndexOf($buf, [byte]10) + 1   # start on a whole line
        $fs.SetLength(0)
        $fs.Write($buf, $at, $n - $at)
      } finally { $fs.Close() }
    } catch { Write-Log "Could not shorten $($f.Name): $($_.Exception.Message)" }
  }
}

function Get-Size($items) {
  $sum = [int64]0
  foreach ($i in $items) { foreach ($f in (Get-ChildItem -LiteralPath $i.FullName -Recurse -Force -File -ErrorAction SilentlyContinue)) { $sum += $f.Length } }
  $sum
}
function Invoke-Clean {
  $c = Read-Config
  $dirs = { param($rel, $filter = '*') if (Test-Path (P $rel)) { Get-ChildItem (P $rel) -Directory -Filter $filter } }
  $used = @((Get-PhpMap $c).Values | ForEach-Object Dir)
  # The newest copy of InitDev itself stays, for dev update self --rollback
  $selves = @(& $dirs 'backup' 'initdev-*' | Where-Object { Get-SelfVersion $_.FullName } | Sort-Object LastWriteTime)
  $groups = @(
    @{ Title = 'Old PHP and Nginx versions, old InitDev copies, unfinished downloads, large logs'; Default = $true; Logs = $true
      Items = @(Get-PhpAll | Where-Object { $_.Dir -notin $used } | ForEach-Object { Get-Item -LiteralPath $_.Dir }) +
        @(& $dirs 'bin/nginx' | Where-Object { $_.Name -ne $c.nginx }) + @($selves | Select-Object -SkipLast 1) +
        @(if (Test-Path (P 'tmp')) { Get-ChildItem (P 'tmp') | Where-Object { $_.Name -match '^(unzip-|initdev-)|\.(zip|part|exe)$|^import-' -and $_.LastWriteTime -lt (Get-Date).AddHours(-1) } }) }
    @{ Title = 'Old MariaDB versions AND the databases kept with them. After this, dev use mariadb cannot return to them'; Default = $false
      Items = @(& $dirs 'bin/mariadb' | Where-Object { $_.Name -ne $c.mariadb }) + @(& $dirs 'data' 'mariadb-*' | Where-Object { $_.Name -ne $c.mariadb }) }
    @{ Title = 'Sites removed with dev remove, including their code and database exports'; Default = $false
      Items = @(& $dirs 'backup' 'removed-*') }
  )
  $any = $false; $freed = [int64]0
  foreach ($g in $groups) {
    $logs = if ($g.Logs) { @(Get-ChildItem (P 'logs') -Filter *.log -File | Where-Object { $_.Length -gt 1MB -and $_.Name -notlike 'app-*' }) }
    if (-not $g.Items.Count -and -not $logs) { continue }
    $any = $true
    Step $g.Title
    $total = [int64]0
    foreach ($i in @($g.Items) + @($logs)) {
      if (-not $i) { continue }
      $n = Get-Size @($i); $total += $n
      Say ('  {0,10}  {1}' -f (Format-Size $n), $i.FullName.Substring($Root.Length + 1))
    }
    if (-not (Ask-Yes "Delete these ($(Format-Size $total))?" $g.Default)) { continue }
    foreach ($i in $g.Items) {
      $n = Get-Size @($i)
      $gone = if ($i.PSIsContainer) { Remove-Tree $i.FullName } else { Remove-Item -LiteralPath $i.FullName -Force -ErrorAction SilentlyContinue; -not (Test-Path -LiteralPath $i.FullName) }
      if ($gone) { $freed += $n } else { Warn "Some files of $($i.Name) are in use and were kept" }
    }
    if ($logs) { $n = Get-Size $logs; Limit-Logs 1MB 200KB; $freed += $n - (Get-Size $logs) }
  }
  if (-not $any) { Say 'Nothing to clean.'; return }
  Ok "$(Format-Size $freed) freed. Database backups in backup\ are never deleted here."
}

# ---------------------------------------------------------------- commands: update, switch versions

function Invoke-Update([string]$what, [string]$ver, [bool]$rc, $o) {
  $c = Read-Config
  switch ($what) {
    'php' {
      $minor = Install-Php $ver $rc
      if ($c.phpPins[$minor]) { $c.phpPins.Remove($minor); Save-Config $c }
      Repair-VcRuntime $c
      Set-PhpCurrent $c
      Sync-All $c
      Say "PHP $minor is ready. Use it everywhere: dev use php $minor   |   for one site: dev use php $minor <name>"
    }
    'mariadb' { Update-MariaDb $c $ver }
    'nginx' {
      $new = Install-Nginx $ver
      if ($new -eq $c.nginx) { Say 'Already up to date.'; return }
      $c.nginx = $new; Save-Config $c; Sync-All $c
    }
    'tools' { Install-Tools -Force }
    'self' { Update-Self $o }
    default { Fail 'Usage: dev update php [8.4] [--rc] | mariadb [11.8|latest] | nginx | tools | self' }
  }
}
function Update-MariaDb($c, [string]$want) {
  $r = Get-MariaDbRelease $want
  $old = $c.mariadb
  if ($r.Name -eq $old) { Say "Already on $old."; return }
  $ov = ($old -split '-')[1]; $nv = ($r.Name -split '-')[1]
  if ((Compare-Ver $nv) -lt (Compare-Ver $ov)) { Fail "Data from $ov cannot be downgraded to $nv. To return to a version you used before: dev use mariadb $nv" }
  $newData = P "data/$($r.Name)"
  if (Test-Path $newData) { Fail "$newData already exists from an earlier upgrade. Switch to it with: dev use mariadb $nv" }
  Install-Zip $r.Url (P "bin/mariadb/$($r.Name)") $r.Sha

  Step 'Backing up before the upgrade'
  $dir = P ('backup/before-{0}-{1:yyyyMMdd-HHmmss}' -f $nv, (Get-Date))
  Use-Db $c { param($port) Export-Dbs $c $port $dir }
  $was = Test-Running
  if ($was) { Stop-All }
  try {
    Step "Copying data to $($r.Name) and upgrading it"
    Copy-Item (Get-DbData $c) $newData -Recurse
    $c.mariadb = $r.Name; Save-Config $c
    Use-Db $c {
      param($port)
      $out = Invoke-Native (Get-DbTool $c 'mariadb-upgrade', 'mysql_upgrade') ((Get-DbArgs $port) + '--force')
      if ($LASTEXITCODE -ne 0) { Fail "mariadb-upgrade failed:`n$($out -join "`n")" }
    }
  } catch {
    $c.mariadb = $old; Save-Config $c; Write-DbConfig $c
    if (Test-Path $newData) { Move-Item $newData "$newData.failed-$(Get-Date -Format HHmmss)" }
    Warn "The upgrade failed, so InitDev went back to $old. The old data is untouched."
    if ($was) { Start-All }
    throw
  }
  Write-Shims $c
  Ok "Now using $($r.Name). The previous version and its data were kept."
  if ($was) { Start-All }
}
function Invoke-Use([string]$what, [string]$ver, [string]$site) {
  $c = Read-Config
  if ($what -eq 'php') {
    if ($ver -notmatch '^(\d+\.\d+)(\.\d+(-\d+)?)?$') { Fail 'Usage: dev use php 8.4 [site]' }
    $minor = $Matches[1]
    if ($Matches[2]) {
      if (-not (Get-PhpAll | Where-Object { $_.Version -eq $ver })) { Fail "PHP $ver is not installed. Installed: $((Get-PhpAll | ForEach-Object Version) -join ', ')" }
      $c.phpPins[$minor] = $ver
    } elseif (-not (Get-PhpMap $c)[$minor]) { Fail "PHP $minor is not installed. Get it with: dev update php $minor" }
    if ($site) { $s = Find-Site $c $site; Set-SiteOption $c $s.Name @{ php = $minor } } else { $c.defaultPhp = $minor }
    Save-Config $c
    Set-PhpCurrent $c
    Sync-All $c
    [void](Wait-Until { -not (Test-Running) -or (Test-Port (Get-PhpPort $minor)) } 15)
    Ok $(if ($site) { "$site now uses PHP $ver" } else { "Default PHP is now $ver (sites with their own version keep it)" })
  } elseif ($what -eq 'mariadb') {
    $n = Get-ChildItem (P 'bin/mariadb') -Directory | Where-Object { $_.Name -eq "mariadb-$ver-winx64" }
    if (-not $n -or -not (Test-Path (P "data/$($n.Name)/mysql"))) { Fail "MariaDB $ver was never used here. Available: $((Get-ChildItem (P 'data') -Directory | ForEach-Object Name) -join ', ')" }
    Warn "Each MariaDB version has its own data. Changes made in $($c.mariadb) will not appear in $($n.Name)."
    if (-not (Ask-Yes 'Continue?' $false)) { return }
    $was = Test-Running; if ($was) { Stop-All }
    $c.mariadb = $n.Name; Save-Config $c; Write-DbConfig $c; Write-Shims $c
    if ($was) { Start-All }
  } else { Fail 'Usage: dev use php 8.4 [site] | dev use mariadb 11.8.5' }
}

# ---------------------------------------------------------------- commands: create sites

function New-SiteDir([string]$name) {
  Test-SiteName $name
  $d = P "www/$name"
  if ((Test-Path $d) -and (Get-ChildItem $d -Force | Select-Object -First 1)) { Fail "The folder www\$name is not empty." }
  $c = Read-Config
  if ($c.sites[$name]) {
    if ($c.sites[$name].folder) { Fail "$name.test already points to $($c.sites[$name].folder). Remove it first: dev remove $name" }
    # Settings of an earlier site with this name
    $c.sites.Remove($name); Save-Config $c
  }
  $d
}
function New-PhpSite([string]$name, $o) {
  $d = New-SiteDir $name
  $c = Read-Config
  Save-Text (Join-Path $d 'index.php') "<?php`necho '<h1>$name.test</h1><p>PHP ' . PHP_VERSION . '</p>';`n"
  if ($o.php) { Set-SiteOption $c $name @{ php = $o.php }; Save-Config $c }
  if ($o.db) { Use-Db $c { param($port) New-Db $c $port $name }; Ok "Database: $name" }
  Sync-All $c -Hosts
  Ok "http://$name.test"
}
function Assert-Running { if (-not (Test-Running)) { Fail 'Start InitDev first: dev start' } }

function New-WpSite([string]$name, $o) {
  Assert-Running
  $d = New-SiteDir $name
  $c = Read-Config
  $dbPort = [int]$c.ports.db
  New-Db $c $dbPort $name
  if (Get-TableCount $c $dbPort $name) { Fail "Database '$name' already has tables. Pick another name, or delete the old database: dev remove $name --db" }
  if ($o.php) { Set-SiteOption $c $name @{ php = $o.php }; Save-Config $c }
  $php = Get-PhpExe $c $o.php
  $wp = @((P 'bin/tools/wp-cli.phar'), "--path=$d", '--allow-root')
  $url = "http://$name.test"
  Ensure-Dir $d
  Step 'Downloading WordPress'
  Invoke-Live $php ($wp + @('core', 'download', "--locale=$(if ($o.locale) { $o.locale } else { 'en_US' })"))
  Invoke-Live $php ($wp + @('config', 'create', "--dbname=$name", '--dbuser=root', '--dbpass=', "--dbhost=127.0.0.1:$dbPort", '--skip-check'))
  foreach ($k in 'WP_DEBUG', 'WP_DEBUG_LOG') { Invoke-Live $php ($wp + @('config', 'set', $k, 'true', '--raw')) }
  Invoke-Live $php ($wp + @('config', 'set', 'WP_ENVIRONMENT_TYPE', 'local'))
  Step 'Installing WordPress'
  Invoke-Live $php ($wp + @('core', 'install', "--url=$url", "--title=$name", '--admin_user=admin', '--admin_password=admin', "--admin_email=admin@$name.test", '--skip-email'))
  Invoke-Live $php ($wp + @('option', 'update', 'permalink_structure', '/%postname%/'))
  if ($o.redis) {
    Step 'Enabling Redis Object Cache'
    Invoke-Live $php ($wp + @('config', 'set', 'WP_REDIS_HOST', '127.0.0.1'))
    Invoke-Live $php ($wp + @('config', 'set', 'WP_REDIS_PORT', "$($c.ports.redis)", '--raw'))
    Invoke-Live $php ($wp + @('config', 'set', 'WP_REDIS_PREFIX', "${name}:"))
    Invoke-Live $php ($wp + @('plugin', 'install', 'redis-cache', '--activate'))
    Invoke-Live $php ($wp + @('redis', 'enable'))
  }
  Sync-All $c -Hosts
  Ok "$url          log in at: $url/wp-admin  (admin / admin)"
}

function Set-EnvLine([string]$text, [string]$key, [string]$value) {
  $rx = "(?m)^#?\s*$key=.*$"
  if ([regex]::IsMatch($text, $rx)) { ([regex]$rx).Replace($text, "$key=$value", 1) } else { $text.TrimEnd() + "`n$key=$value`n" }
}
function New-LaravelSite([string]$name, $o) {
  Assert-Running
  $d = New-SiteDir $name
  $c = Read-Config
  if ($o.php) { Set-SiteOption $c $name @{ php = $o.php }; Save-Config $c }
  $php = Get-PhpExe $c $o.php
  $composer = P 'bin/tools/composer.phar'
  Step 'Creating the Laravel project'
  Invoke-Live $php @($composer, 'create-project', 'laravel/laravel', $d, '--prefer-dist')
  Invoke-Live $php @($composer, 'require', 'predis/predis', "--working-dir=$d")
  New-Db $c ([int]$c.ports.db) $name
  $f = Join-Path $d '.env'
  $t = [IO.File]::ReadAllText($f, $Utf8).Replace("`r`n", "`n")
  $set = [ordered]@{ APP_NAME = $name; APP_URL = "http://$name.test"; DB_CONNECTION = 'mysql'; DB_HOST = '127.0.0.1'; DB_PORT = $c.ports.db; DB_DATABASE = $name; DB_USERNAME = 'root'; DB_PASSWORD = ''; REDIS_CLIENT = 'predis' }
  if ($o.redis) { $set.CACHE_STORE = 'redis' }
  $set.MAIL_MAILER = 'sendmail'
  $set.MAIL_SENDMAIL_PATH = "'$(Get-SendmailCommand (P 'bin/php-current/php.exe'))'"
  foreach ($k in $set.Keys) { $t = Set-EnvLine $t $k "$($set[$k])" }
  Save-Text $f $t
  Invoke-Live $php @((Join-Path $d 'artisan'), 'migrate', '--force')
  Sync-All $c -Hosts
  Ok "http://$name.test"
}
function Set-AppSite([string]$name, $o, [string]$type) {
  Test-SiteName $name
  $c = Read-Config
  $v = @{ type = $type }
  if ($o.path) { $v.folder = (Resolve-Path $o.path).ProviderPath } else { Ensure-Dir (P "www/$name") }
  if ($o.port) { $v.port = [int]$o.port }
  if ($o.cmd) { $v.cmd = $o.cmd }
  Set-SiteOption $c $name $v
  if (-not $c.sites[$name].port) { $c.sites[$name].port = Get-FreeAppPort $c }
  Save-Config $c
  Sync-All $c -Hosts
  $s = Find-Site $c $name
  Ok "http://$name.test -> port $($s.Port)"
  if ($s.Cmd) { Say "  Start the app: dev run $name   (command: $($s.Cmd))" } else { Say "  No start command known. Set one with: dev $type $name --cmd `"npm run dev`"" }
}
function Invoke-Run([string]$name) {
  $c = Read-Config
  $s = Find-Site $c $name
  if ($s.Type -notin 'node', 'app') { Fail "$name is a $($s.Type) site, dev start is all it needs. To run npm, use: dev shell $name" }
  if (-not $s.Cmd) { Fail "No start command known. Set one with: dev node $name --cmd `"npm run dev`"" }
  if (-not $s.Port) { Sync-All $c; $s = Find-Site (Read-Config) $name }
  if ($s.Auto -and (Test-Running)) { Fail "$name already runs in the background. Turn that off with: dev autostart off $name" }
  Say "$($s.Url)   command: $($s.Cmd)   (Ctrl+C to stop)"
  $env:PORT = "$($s.Port)"
  if ($c.https) { $env:NODE_EXTRA_CA_CERTS = Join-Path (Get-CaDir) 'ca.crt' }
  $p = if ($IsWin) { Start-Process $env:ComSpec -ArgumentList "/d /s /c `"$($s.Cmd)`"" -WorkingDirectory $s.Dir -NoNewWindow -PassThru }
  else { Start-Process '/bin/sh' -ArgumentList '-c', "`"exec $($s.Cmd)`"" -WorkingDirectory $s.Dir -NoNewWindow -PassThru }
  try {
    $t0 = Get-Date
    while (-not $p.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 180) {
      $ep = Find-AppEndpoint $p.Id $s.Port (((Get-Date) - $t0).TotalSeconds -gt 10)
      if ($ep) {
        if (Update-AppEndpoint $s.Name $ep) { Request-Reload }
        Write-Host "[InitDev] $($s.Url) -> $($ep.host):$($ep.port)" -ForegroundColor Green
        if (-not (Test-Running)) { Warn 'Nginx is not running. Run dev start to make the domain work.' }
        break
      }
      Start-Sleep -Milliseconds 700
    }
    $p.WaitForExit()
  } finally { Stop-Tree $p }
}

function Show-List {
  $c = Read-Config
  $sites = @(Get-Sites $c)
  if (-not $sites.Count) { Say 'No sites yet. Create one with: dev new shop, dev wp blog, dev laravel app'; return }
  $fmt = '  {0,-34} {1,-10} {2,-9} {3}'
  Say ($fmt -f 'URL', 'Type', 'PHP/Port', 'Folder')
  foreach ($s in $sites) {
    $v = if ($s.Type -in 'node', 'app') { ":$($s.Port)" } elseif ($s.Type -eq 'static') { '-' } else { $s.Php }
    Say ($fmt -f $s.Url, $s.Type, $v, $s.Dir)
  }
}
function Enter-Shell([string]$name) {
  $c = Read-Config
  $s = if ($name) { Find-Site $c $name } else { [pscustomobject]@{ Dir = (P 'www'); Php = $c.defaultPhp } }
  $dir = Split-Path (Get-PhpExe $c $s.Php)
  $env:Path = "$dir;$(P 'shims');$env:Path"
  Set-Location $s.Dir
  Say "PHP $($s.Php) | $($s.Dir) | type exit to leave"
  & powershell.exe -NoLogo -ExecutionPolicy Bypass
}
function Invoke-Logs([string]$name, [string]$target, $o) {
  $c = Read-Config
  if ($name -eq 'open') { Open-Page 'log'; return }
  if ($name -eq 'clear') {
    if (-not $target -and -not $o.yes -and -not (Ask-Yes 'Empty the logs of all sites and of InitDev?' $true)) { return }
    Invoke-PageTool $c 'log' @('clear', $target | Where-Object { $_ }) @{}
    return
  }
  if ($name -eq 'help') {
    Say @"
  dev logs                         newest problems of all sites and services, repeated ones once
  dev logs <name>                  a site, or initdev | nginx | mariadb | redis | php | php-8.4
      --level=warning              only warnings and worse: fatal, error, warning, notice, info
      --since=10m                  only the last 10 minutes; also 30s, 2h, 1d
      --find="text"  --limit=50  --json
  dev logs <name> -f               follow the file as it grows
  dev logs clear [name]            empty all logs, or those of one site or service
  dev logs open                    the log page (http://log.test)
"@
    return
  }
  if ($o.follow) { Watch-Log $c $name; return }
  $argv = @('show')
  if ($name) { $argv += $name }
  foreach ($k in 'level', 'since', 'find', 'limit') { if ($o[$k]) { $argv += "--$k=$($o[$k])" } }
  Invoke-PageTool $c 'log' $argv $o
}
# dev logs -f: the newest lines are at the bottom here
function Watch-Log($c, [string]$name) {
  if (-not $name) { $name = 'initdev' }
  $name = $name -replace '\.test$', ''
  if ($name -eq 'php') { $name = "php-$($c.defaultPhp)" }
  $try = @((P "logs/$name.log"), (P "logs/app-$name.log"))
  $s = Get-Sites $c | Where-Object { $_.Name -eq $name }
  if ($s) {
    # WordPress and Laravel write their own log
    $try += Join-Path $s.Dir 'wp-content/debug.log'
    $try += @(Get-ChildItem (Join-Path $s.Dir 'storage/logs') -Filter 'laravel*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | ForEach-Object FullName)
  }
  $f = $try | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  if (-not $f -and $s) { Say "$name has not logged anything yet.$(if ($s.Type -notin 'node', 'app', 'static') { " PHP errors are in: dev logs php-$($s.Php) -f" })"; return }
  if (-not $f) { Fail "No log named '$name'. Available: $((Get-ChildItem (P 'logs') -Filter *.log | ForEach-Object BaseName) -join ', ')" }
  Write-Host "$f   (Ctrl+C to stop)" -ForegroundColor Cyan
  Get-Content -LiteralPath $f -Tail 40 -Encoding UTF8 -Wait
}

# ---------------------------------------------------------------- updating InitDev itself

# Runs another copy of this script in its own process and returns the exit code.
# No pipe and no -Wait: both would also wait for the supervisor that "start" leaves running.
function Invoke-Self([string]$argument) {
  $policy = if ($IsWin) { '-ExecutionPolicy Bypass ' } else { '' }
  $p = Start-Process (Get-Process -Id $PID).Path -ArgumentList "-NoLogo -NoProfile $policy-File `"$Self`" $argument" -NoNewWindow -PassThru
  $null = $p.Handle
  $p.WaitForExit()
  $p.ExitCode
}
function Get-SelfFiles([string]$dir) {
  foreach ($n in 'core', 'dev.cmd', 'README.md', 'LICENSE', 'CHANGELOG.md') { $f = Join-Path $dir $n; if (Test-Path -LiteralPath $f) { Get-Item -LiteralPath $f } }
}
function Get-SelfVersion([string]$dir) {
  $f = Join-Path $dir 'core/initdev.ps1'
  if (-not (Test-Path $f)) { return $null }
  if ([IO.File]::ReadAllText($f, $Utf8) -match "(?m)^\`$Version = '(\d+\.\d+\.\d+)'") { $Matches[1] } else { '0.0.0' }
}
# Refuses a package that is incomplete or does not parse
function Test-SelfPackage([string]$dir) {
  foreach ($n in 'core/initdev.ps1', 'core/pages/index.html', 'dev.cmd') { if (-not (Test-Path (Join-Path $dir $n))) { Fail "The package is incomplete: $n is missing" } }
  $errs = $null; $tok = $null
  [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $dir 'core/initdev.ps1'), [ref]$tok, [ref]$errs)
  if ($errs.Count) { Fail "The new script does not parse: $($errs[0].Message)" }
}
function Copy-SelfFiles([string]$from, [string]$to) {
  Ensure-Dir $to
  foreach ($i in (Get-SelfFiles $from)) {
    $dst = Join-Path $to $i.Name
    if ($i.PSIsContainer) {
      Ensure-Dir $dst
      foreach ($f in (Get-ChildItem -LiteralPath $i.FullName -Recurse -File)) {
        $t = $dst + $f.FullName.Substring($i.FullName.Length)
        Ensure-Dir (Split-Path $t)
        Copy-Item -LiteralPath $f.FullName $t -Force
      }
    } else { Copy-Item -LiteralPath $i.FullName $dst -Force }
  }
}
function Backup-Self {
  $dir = P ('backup/initdev-{0}-{1:yyyyMMdd-HHmmss}' -f (Get-SelfVersion $Root), (Get-Date))
  Copy-SelfFiles $Root $dir
  $dir
}
# Services that answer right now. Apps are left out: they may be off for their own reasons.
function Get-HealthyServices {
  $f = P 'run/status.json'
  if (-not (Test-Running) -or -not (Test-Path $f)) { return }
  try { $s = ConvertTo-Hash ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) } catch { return }
  foreach ($n in $s.Keys) { if ($n -notlike 'app-*' -and $s[$n].pid -and (Test-Port $s[$n].port)) { $n } }
}
# Swaps in the files from $dir. If the services do not come back, the previous version returns.
function Install-Self([string]$dir) {
  Test-SelfPackage $dir
  $new = Get-SelfVersion $dir
  $was = Test-Running
  $before = @(Get-HealthyServices)
  $keep = Backup-Self
  Say "  The current version is saved in $keep"
  if ($was) { Stop-All }
  $problem = $null
  try {
    Copy-SelfFiles $dir $Root
    if ((Invoke-Self '__check') -ne 0) { $problem = 'the new version could not prepare its configuration' }
    elseif ($was) {
      if ((Invoke-Self 'start') -ne 0) { $problem = 'the new version did not start' }
      elseif (-not (Wait-Until { $now = @(Get-HealthyServices); -not ($before | Where-Object { $_ -notin $now }) } 45)) {
        $now = @(Get-HealthyServices)
        $problem = "not running after the update: $(($before | Where-Object { $_ -notin $now }) -join ', ')"
      }
    }
  } catch { $problem = $_.Exception.Message }
  if (-not $problem) { Ok "InitDev $new is installed. Your sites, databases and settings were not changed."; return }

  Warn "Update failed: $problem"
  Step "Returning to InitDev $(Get-SelfVersion $keep)"
  if (Test-Running) { Stop-All }
  Copy-SelfFiles $keep $Root
  [void](Invoke-Self '__check')
  if ($was) { [void](Invoke-Self 'start') }
  Fail "InitDev was not updated. You are back on $(Get-SelfVersion $Root)."
}
function Update-Self($o) {
  if (Test-Path (P '.git')) { Fail 'This folder is a Git checkout. Update it with: git pull' }
  if ($o.rollback) {
    $last = Get-ChildItem (P 'backup') -Directory -Filter 'initdev-*' -ErrorAction SilentlyContinue |
      Where-Object { $v = Get-SelfVersion $_.FullName; $v -and $v -ne $Version -and (Compare-Ver $v) -ge (Compare-Ver '1.1.0') } | Sort-Object LastWriteTime | Select-Object -Last 1
    if (-not $last) { Fail 'There is no earlier version to return to.' }
    if (Ask-Yes "Return from $Version to $(Get-SelfVersion $last.FullName)?" $true) { Install-Self $last.FullName }
    return
  }
  try { $rel = Get-Json "https://api.github.com/repos/$Repo/releases/latest" }
  catch { Fail "Could not read the latest release from GitHub: $($_.Exception.Message)" }
  $new = "$($rel.tag_name)".TrimStart('v')
  if ($new -notmatch '^\d+\.\d+\.\d+$') { Fail "Unexpected release name: $($rel.tag_name)" }
  if ((Compare-Ver $new) -le (Compare-Ver $Version)) { Say "InitDev $Version is up to date."; return }
  $zip = $rel.assets | Where-Object { $_.name -match '^InitDev-[\d.]+\.zip$' } | Select-Object -First 1
  if (-not $zip) { Fail "Release $new has no InitDev zip file. See https://github.com/$Repo/releases" }
  if ("$($zip.digest)" -notmatch '^sha256:([0-9a-fA-F]{64})$') { Fail "GitHub gives no SHA-256 for $($zip.name), so it cannot be verified." }
  $sha = $Matches[1]
  Say "InitDev $Version -> $new"
  if ($rel.body) { Say ''; ("$($rel.body)" -split '\r?\n' | Select-Object -First 30) | ForEach-Object { Say "  $_" }; Say '' }
  if (-not (Ask-Yes 'Update now?' $true)) { return }

  $file = P "tmp/$($zip.name)"
  $dir = P "tmp/initdev-$new"
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  try {
    Get-File $zip.browser_download_url $file $sha
    Expand-Zip $file $dir
    if ((Get-SelfVersion $dir) -ne $new) { Fail "The package says it is $(Get-SelfVersion $dir), expected $new" }
    Install-Self $dir
  } finally { if (Test-Path $dir) { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue } }
}

# ---------------------------------------------------------------- setup

function Add-UserPath {
  $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
  $cur = [string]$k.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
  $mine = @($Root, (P 'bin/php-current'), (P 'shims'))
  # Drop the old InitDev paths if the folder was moved
  $oldRoot = [string]$k.GetValue('INITDEV_ROOT', '')
  $rest = $cur.Split(';') | Where-Object { $_ -and $_ -notin $mine -and -not ($oldRoot -and ($_ -eq $oldRoot -or $_.StartsWith("$oldRoot\"))) }
  $k.SetValue('Path', (($mine + $rest) -join ';'), 'ExpandString')
  $k.Close()
  [Environment]::SetEnvironmentVariable('INITDEV_ROOT', $Root, 'User')   # also tells Windows to reload PATH
}

function Invoke-Setup($o) {
  Say ''
  Say "  InitDev $Version - setup"
  if (-not (Test-Installed)) {
    $def = $Root
    if ($env:INITDEV_ROOT -and (Test-Path (Join-Path $env:INITDEV_ROOT 'config/initdev.json'))) { $def = $env:INITDEV_ROOT }
    elseif ($IsWin -and $Root -notlike 'D:\*' -and (New-Object IO.DriveInfo 'D').DriveType -eq 'Fixed') { $def = 'D:\InitDev' }
    $dir = if ($o.dir) { $o.dir } else { Ask 'Install into which folder?' $def }
    $dir = [IO.Path]::GetFullPath($dir).TrimEnd('\', '/')
    if ($dir -match '[^\x21-\x7E]') { Fail 'The path must not contain spaces or non-ASCII characters. Example: D:\InitDev' }
    if ($dir -ne $Root) {
      Ensure-Dir $dir
      if (Test-Path (Join-Path $dir 'core/initdev.ps1')) {
        $keep = Join-Path $dir ('backup/initdev-{0}-{1:yyyyMMdd-HHmmss}' -f (Get-SelfVersion $dir), (Get-Date))
        Copy-SelfFiles $dir $keep
        Say "The previous InitDev is saved in $keep"
      }
      Copy-SelfFiles $Root $dir
      Say "Copied to $dir, continuing there."
      $next = @('--dir', $dir)
      if ($o.php) { $next += @('--php', $o.php) }
      if ($o.yes) { $next += '--yes' }
      & (Join-Path $dir 'dev.cmd') setup @next
      return
    }
  }
  $was = Test-Running
  if ($was) { Stop-All }
  foreach ($d in 'www', 'data', 'logs', 'run', 'tmp', 'backup', 'config', 'bin/php') { Ensure-Dir (P $d) }
  $c = Read-Config

  Step 'Downloading components (a few hundred MB)'
  if (-not $c.nginx -or -not (Test-Path (Get-NginxExe $c))) { $c.nginx = Install-Nginx $null }
  if ((-not (Test-Installed) -and $o.php) -or -not (Get-PhpMap $c)[$c.defaultPhp]) {
    # First install: the version asked for with --php, otherwise the newest stable one
    $want = if ($o.php) { $o.php } elseif (Test-Installed) { $c.defaultPhp } else { $null }
    $c.defaultPhp = Install-Php $want $false
  }
  if (-not $c.mariadb -or -not (Test-Path (Get-DbDir $c))) {
    $r = Get-MariaDbRelease $(if ($c.mariadb) { ($c.mariadb -split '-')[1] })
    Install-Zip $r.Url (P "bin/mariadb/$($r.Name)") $r.Sha
    $c.mariadb = $r.Name
  }
  if (-not $c.redis -or -not (Test-Path (Get-RedisDir $c))) {
    $c.redis = 'Redis-x64-5.0.14.1'
    Install-Zip 'https://github.com/tporadowski/redis/releases/download/v5.0.14.1/Redis-x64-5.0.14.1.zip' (P "bin/redis/$($c.redis)")
  }
  Install-Tools
  Repair-VcRuntime $c

  Step 'Configuring'
  Initialize-DbData $c
  Set-PhpCurrent $c
  Save-Config $c
  Write-AllConfig $c
  Test-NginxConfig $c
  Add-UserPath
  if ($c.https -and -not (Test-CaTrusted)) { try { Enable-Https $c } catch { Warn $_.Exception.Message } }
  Ok 'Added dev, php, composer, wp and mysql to PATH'

  $ops = @()
  $h = Get-HostsText $c
  if ($h.Old -cne $h.New) { $ops += 'hosts' }
  if (Test-Autostart) { $ops += 'task-on' }
  elseif (Ask-Yes 'Start InitDev silently when you log in to Windows?' $true) { $ops += 'task-on' }
  if ($ops) { Invoke-Admin ($ops -join ',') 'update the hosts file / start with Windows' }

  $busy = foreach ($p in $c.ports.http, $c.ports.db, $c.ports.redis) { $x = Get-ForeignPortOwner $p; if ($x) { "port ${p}: $x" } }
  if ($busy) { Warn "In use by other programs. Close them before running dev start:`n       $($busy -join "`n       ")" }
  Say ''
  if ($was -and -not $busy) { Start-All; Ok 'Done. InitDev is running again.' }
  else { Ok 'Done. OPEN A NEW POWERSHELL WINDOW, then run: dev start' }
}

# ---------------------------------------------------------------- command line

function Show-Help {
  Say @'
InitDev - https://inithtml.com

  dev start | stop | restart | status
  dev list                         list all sites
  dev new <name> [--db]            empty PHP site -> http://<name>.test
  dev wp <name> [--redis] [--locale=xx]    ready-to-use WordPress (admin / admin)
  dev laravel <name> [--redis]     new Laravel project + database
  dev node <name> [--port=3000] [--cmd="npm run dev"] [--path=D:\code\api]
  dev app <name> --port=8000 --cmd="python manage.py runserver 8000"
  dev run <name>                   run a Node/Python app and watch its output
  dev sync                         pick up folders added to or removed from www
  dev open [name]                  open a site, or the home page (http://initdev.test), where you can add sites too
  dev shell [name]                 PowerShell in the site folder with its PHP version
  dev remove <name> [--db]         remove a site; its files go to backup
  dev mail                         see the email your sites sent (http://mail.test)

  dev php                          show the PHP settings
  dev php set upload 1G            also: time 600, memory 1G, vars 10000, timezone Asia/Ho_Chi_Minh
  dev php reset [name]             back to the default

  dev use php 8.4 [site]           switch PHP for everything or for one site
  dev use mariadb 11.8.5           return to a MariaDB version you used before
  dev update php [8.4] [--rc]      download the newest PHP
  dev update mariadb [11.8|latest] default: newest LTS; latest: newest stable
  dev update nginx | tools         tools = Composer, WP-CLI, root certificates
  dev update self [--rollback]     update InitDev, or return to the previous version

  dev https on | off | status      https:// for all sites, next to http://
  dev https on | off <site>        make https:// (or http://) the main address

  dev db [name]                    MariaDB command line
  dev db <name> "SELECT ..."       run a query (or --file=query.sql)
  dev db open                      databases, changes and slow queries (http://db.test)
  dev db tables [name]             tables with real row counts and sizes
  dev db mark | diff <name>        remember a database, then show what changed
  dev db check <name>              look for things that make a site slow
  dev db slow [name]               slow queries; also: on [seconds], off, clear
  dev backup [folder] [--db=name]  export all databases, or one
  dev restore <file.sql|.sql.gz> [database] [--force]
  dev restore <file> <site> --url=https://shop.com [--force]
                                   import a live WordPress database and change its address
  dev redis flush                  empty the Redis cache
  dev autostart on | off | status [app]
  dev logs [site|initdev|nginx|mariadb|redis|php] [--level=error] [--since=10m] [--find=text] [--json]
                                   problems, newest first; -f follows the file as it grows
  dev logs open                    the same in the browser (http://log.test)
  dev logs clear [name]            empty all logs, or those of one site or service
  dev ai [--print]                 write www\CLAUDE.md, so Claude Code knows InitDev
  dev clean                        delete old versions and large logs, asks first

  dev setup [--dir=D:\InitDev] [--php=8.4]
                                   install, or repair after reinstalling Windows
  dev version
'@
}

function Invoke-Main([string[]]$argv) {
  $pos = New-Object Collections.Generic.List[string]
  $o = @{}
  $withValue = 'port', 'cmd', 'path', 'php', 'locale', 'dir', 'url', 'file', 'level', 'since', 'find', 'limit'
  for ($i = 0; $i -lt $argv.Count; $i++) {
    if ($argv[$i] -match '^--([a-z-]+)(?:=(.*))?$') {
      $k = $Matches[1]
      if ($argv[$i].Contains('=')) { $o[$k] = $Matches[2] }
      elseif ($k -in $withValue) { $i++; if ($i -ge $argv.Count) { Fail "--$k needs a value" }; $o[$k] = $argv[$i] }
      else { $o[$k] = $true }
    } elseif ($argv[$i] -ceq '-f') { $o.follow = $true }
    else { $pos.Add($argv[$i]) }
  }
  $script:AssumeYes = [bool]$o.yes
  if ($o.php -and $o.php -notmatch '^\d+\.\d+$') { Fail '--php must look like 8.4' }
  $cmd = if ($pos.Count) { $pos[0] } else { 'help' }
  $a1 = if ($pos.Count -gt 1) { $pos[1] }; $a2 = if ($pos.Count -gt 2) { $pos[2] }; $a3 = if ($pos.Count -gt 3) { $pos[3] }
  if ($cmd -notin 'help', '-h', '/?', 'setup', 'version') { Assert-Installed }
  switch ($cmd) {
    'start' { Start-All }
    'stop' { Stop-All }
    'restart' { Stop-All; Start-All }
    'status' { Show-Status }
    'list' { Show-List }
    'new' { New-PhpSite $a1 $o }
    'wp' { New-WpSite $a1 $o }
    'laravel' { New-LaravelSite $a1 $o }
    'node' { Set-AppSite $a1 $o 'node' }
    'app' { Set-AppSite $a1 $o 'app' }
    'run' { Invoke-Run $a1 }
    'sync' { Sync-All (Read-Config) -Hosts; Show-List }
    'open' { if ($a1) { Start-Process (Find-Site (Read-Config) $a1).Url } else { Open-Page 'initdev' } }
    'shell' { Enter-Shell $a1 }
    'remove' { Remove-Site $a1 $o }
    'mail' { Open-Page 'mail' }
    'ai' { Invoke-Ai $o }
    'php' { Invoke-PhpSettings $a1 $a2 $a3 }
    'clean' { Invoke-Clean }
    'use' { Invoke-Use $a1 $a2 $a3 }
    'update' { Invoke-Update $a1 $a2 ([bool]$o.rc) $o }
    'db' { Invoke-Db $a1 $a2 $a3 $o }
    'backup' { Invoke-Backup $a1 $o.db }
    'restore' { Invoke-Restore $a1 $a2 $o }
    'redis' {
      if ($a1 -ne 'flush') { Fail 'Usage: dev redis flush' }
      Assert-Running; $c = Read-Config
      Invoke-Live (Join-Path (Get-RedisDir $c) 'redis-cli.exe') @('-h', '127.0.0.1', '-p', "$($c.ports.redis)", 'flushall')
    }
    'https' { Invoke-Https $a1 $a2 }
    'autostart' { Invoke-Autostart $a1 $a2 }
    'logs' { Invoke-Logs $a1 $a2 $o }
    'setup' { Invoke-Setup $o }
    'version' { Say "InitDev $Version" }
    '__check' { $c = Read-Config; Write-AllConfig $c; Test-NginxConfig $c }
    '__supervise' { Invoke-Supervisor }
    '__admin' { Invoke-AdminOps $a1 $a2 }
    '__elevate' { if ($a1 -eq 'hosts') { Invoke-Admin 'hosts' 'add the .test domains to the hosts file' } }
    default { if ($cmd -notin 'help', '-h', '/?') { Warn "Unknown command '$cmd'" }; Show-Help }
  }
}

# "powershell -File" splits --cmd="npm run dev:web" at the colon, so read the arguments from the command line itself
function Get-RealArgs($given) {
  $all = @([Environment]::GetCommandLineArgs())
  for ($i = 0; $i -lt $all.Count - 1; $i++) {
    if ($all[$i] -eq '-File') {
      if ((Split-Path $all[$i + 1] -Leaf) -eq (Split-Path $Self -Leaf)) { return @($all | Select-Object -Skip ($i + 2)) }
      break
    }
  }
  @($given | ForEach-Object { [string]$_ })
}

if ($env:INITDEV_TEST) { return }
try { Invoke-Main @(Get-RealArgs $args) }
catch {
  Write-Host "`n$($_.Exception.Message)" -ForegroundColor Red
  if ($env:INITDEV_DEBUG) { Write-Host $_.ScriptStackTrace }
  exit 1
}
