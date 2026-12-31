# InitDev

A small, free, local web development environment for Windows, driven from PowerShell.

InitDev downloads Nginx, PHP, MariaDB and Redis, wires them together, and gives every project its own `.test` domain. There is no GUI, no Windows service and no license popup: just one `dev` command and one folder you can move or delete.

```powershell
dev start
dev wp blog --redis       # http://blog.test, WordPress installed and ready
dev laravel shop          # http://shop.test, with its own database
dev node api              # http://api.test -> your Node.js app
```

## Features

- **Automatic domains.** Every folder in `www` becomes `http://<folder>.test`.
- **A home page for your sites.** `http://initdev.test` lists them, adds new ones and changes their PHP version, without a terminal.
- **WordPress in one command**, optionally with Redis object cache.
- **Laravel in one command**, with the database, `.env` and Redis client configured.
- **Node.js, Python and anything else that opens a port**, behind a clean domain with WebSocket support.
- **Several PHP versions at once.** Pick one per site and switch at any time.
- **Safer MariaDB upgrades.** InitDev exports your databases, upgrades a copy of the data, and rolls back if anything fails.
- **A mail page.** Email sent by PHP and WordPress is caught and shown at `http://mail.test`, in English or Vietnamese. Nothing is delivered.
- **A database page.** `http://db.test` shows sizes, rows, slow queries, common problems and exactly what a migration changed. It is read only.
- **A log page.** `http://log.test` collects the errors of every site, newest first, with repeated ones listed once. No more digging for `debug.log`.
- **Ready for AI assistants.** `dev ai` tells Claude Code how to use InitDev, and every database command has a `--json` form.
- **Live WordPress database to local in one command**, including the change of address.
- **PHP limits in one command**: upload size, run time, memory. Nginx follows by itself.
- **Silent start with Windows**, with no window and no tray icon.
- **Optional HTTPS**, with a certificate that is created on your computer and only valid for `.test`.
- **Updates that can be undone.** `dev update self` verifies the download and returns to the old version if the services do not come back.
- **Crash recovery.** A background supervisor restarts services that stop.
- **Survives a Windows reinstall.** Keep everything on another drive and run `dev.cmd setup` again.

## Requirements

- Windows 10 or 11, 64-bit
- Windows PowerShell 5.1 (included with Windows) or later
- An internet connection for setup and updates
- [Node.js](https://nodejs.org/), only for Node.js projects. InitDev uses the version already on your computer.

## Installation

1. Download the latest zip from the [Releases](../../releases) page and extract it.
2. Open PowerShell normally, **not** as administrator, in the extracted folder and run:

   ```powershell
   .\dev.cmd setup
   ```

3. Choose where to install. If you have a `D:` drive, InitDev suggests `D:\InitDev` so your projects survive a Windows reinstall. The path must not contain spaces or non-ASCII characters.
4. Open a **new** PowerShell window and run:

   ```powershell
   dev start
   ```

Windows may ask for administrator rights to edit the `hosts` file, register the start-with-Windows task, or install the Microsoft Visual C++ Runtime.

Setup installs the newest stable PHP. To start with another version, run `.\dev.cmd setup --php 8.4`.

Close other local servers (XAMPP, WampServer, IIS...) first, because InitDev uses ports 80, 3306 and 6379, plus 443 if you turn on HTTPS.

### Updating InitDev itself

```powershell
dev update self
```

InitDev shows the release notes and asks before changing anything. It checks the SHA-256 published by GitHub, saves the current version in `backup`, installs the new one and restarts. If the services do not come back, the previous version is restored. Your sites, databases and settings are not touched.

To return to the previous version later, run `dev update self --rollback`.

**From 1.0.0:** this command does not exist there yet. Extract the new release, run `.\dev.cmd setup` from it and choose your existing InitDev folder.

## Commands

### Everyday use

| Command | What it does |
|---|---|
| `dev start` / `stop` / `restart` / `status` | Control all services |
| `dev list` | List all sites |
| `dev sync` | Pick up folders you added to or removed from `www` |
| `dev open [name]` | Open a site in your browser, or the InitDev home page |
| `dev shell [name]` | PowerShell in the site folder, with that site's PHP version |
| `dev logs [name]` | Show problems, newest first: of everything, a site, `initdev`, `nginx`, `mariadb`, `redis` or `php`. See [Reading logs](#reading-logs). |
| `dev logs clear [name]` | Empty all logs, or those of one site or service |
| `dev mail` | See the email your sites sent |
| `dev db open` | Look at your databases |
| `dev clean` | Delete old versions and shorten large logs. Shows the sizes and asks first. |

`php`, `composer`, `wp`, `mysql`, `mysqldump` and `redis-cli` also work in any PowerShell window. They use the default PHP version.

### Home page

Open `http://initdev.test`, `http://localhost` or run `dev open`. The page lists your sites with links to their WordPress admin, database and logs, and shows new errors and unread mail.

- **Add site** creates a WordPress, Laravel or PHP site, or gives a `.test` address to an app that you start yourself. It runs the same commands as below and shows what they print.
- **Settings** of a site shows its folder and database, changes its PHP version, or removes it. The folder and an export of the database go to `backup`, as with `dev remove`.
- **Refresh list** does the same as `dev sync`.

Windows asks for administrator rights when a new address has to be added to the `hosts` file. If you do not see the question, look for a flashing icon in the taskbar. If you miss it, choose **Add now** on the page or run `dev sync`.

### Keyboard shortcuts

They work on the home, mail, database and log pages. `Alt+/` shows all shortcuts of the page you are on.

| Keys | What they do |
|---|---|
| `Alt+1` `Alt+2` `Alt+3` `Alt+4` | Home, mail, database and log page |
| `Alt+Q` | Search |
| `Alt+J` / `Alt+K` | Next / previous item |
| `Alt+↓` / `Alt+↑` | Next / previous entry in the left column |
| `Alt+,` / `Alt+.` | Previous / next tab |
| `Alt+N` | Add a site; next unread message; set a mark; only show logs from now on |
| `Alt+L` | Switch between English and Vietnamese |

### Creating sites

| Command | What it does |
|---|---|
| `dev new <name> [--db]` | Empty PHP site, optionally with a database |
| `dev wp <name> [--redis] [--locale=xx]` | WordPress; log in with `admin` / `admin` |
| `dev laravel <name> [--redis]` | Laravel project with a database |
| `dev node <name> [--port=3000] [--cmd="npm run dev"] [--path=D:\code\api]` | Link a Node.js app |
| `dev app <name> --port=8000 --cmd="..."` | Link any other app that listens on a port |
| `dev run <name>` | Run a linked app and watch its output |

Add `--php=8.4` to `new`, `wp` or `laravel` to use a specific PHP version.

### Removing sites

| Command | What it does |
|---|---|
| `dev remove <name>` | Remove a site and keep its database |
| `dev remove <name> --db` | Remove a site and its database |

InitDev shows what will happen and asks first. Nothing is lost: the site folder and an export of the database go to `backup\removed-<name>-<date>`. A project outside `www` is only unlinked.

To bring a site back, move its folder to `www`, run `dev sync`, then `dev restore` with the exported `.sql` file. To free the space, run `dev clean`.

### Existing projects

Already have a project? Copy it into `www` and run `dev sync`. InitDev recognizes WordPress, Laravel, Node.js, plain PHP and static sites, including projects served from `public` or `public_html`.

### PHP settings

```powershell
dev php                               # show the current values
dev php set upload 1G
dev php reset                         # back to the defaults
```

| Name | Default | PHP setting |
|---|---|---|
| `upload` | `512M` | `upload_max_filesize`, with `post_max_size` and the Nginx limit to match |
| `time` | `300` | `max_execution_time` in seconds, `0` for no limit |
| `memory` | `512M` | `memory_limit`, `-1` for no limit |
| `vars` | `5000` | `max_input_vars` |
| `timezone` | `UTC` | `date.timezone`, for example `Asia/Ho_Chi_Minh` |

These apply to every PHP version. Only PHP restarts, the database keeps running. For any other setting, see [Customization](#customization).

### Versions

| Command | What it does |
|---|---|
| `dev update php [8.4]` | Download the newest PHP, or the newest build of one branch |
| `dev update php --rc` | Download a PHP pre-release |
| `dev use php 8.4 [site]` | Switch PHP for everything, or for one site |
| `dev use php 8.4.10` | Pin an exact version you have installed |
| `dev update mariadb` | Upgrade to the newest long-term release |
| `dev update mariadb latest` | Upgrade to the newest stable release |
| `dev use mariadb 11.8.5` | Return to a version you used before |
| `dev update nginx` / `dev update tools` | Update Nginx, or Composer and WP-CLI |
| `dev update self [--rollback]` | Update InitDev, or return to the previous version |

Each MariaDB version keeps its own data. If you return to an older version, you see your databases as they were before the upgrade.

### Data

| Command | What it does |
|---|---|
| `dev db [name]` | MariaDB command line, in the database of a site if you name one |
| `dev db <name> "SELECT ..."` | Run a query. Use `--file=query.sql` for a longer one |
| `dev backup [folder]` | Export all databases as `.sql` files |
| `dev backup --db=shop` | Export one database |
| `dev restore <file> [database] [--force]` | Import a `.sql` or `.sql.gz` dump. MySQL 8 dumps are converted automatically. |
| `dev restore <file> <site> --url=https://shop.com [--force]` | Import the database of a live WordPress site and change its address |
| `dev redis flush` | Empty the Redis cache |

To connect with a database client, use host `127.0.0.1`, port `3306`, user `root` and no password.

`dev backup` covers databases only. Keep your code in Git.

### Checking databases

Open `http://db.test` or run `dev db open`. The page shows every database with the site that uses it, the size and real row count of each table, its rows and structure, and lets you run queries. It works in English and Vietnamese.

**The page cannot change data.** It uses a MariaDB account that may only read, and accepts only statements such as `SELECT`, `SHOW` and `EXPLAIN`. To change something, use `dev db`.

| Command | What it does |
|---|---|
| `dev db tables [name]` | List databases, or the tables of one with real row counts and sizes |
| `dev db mark <name>` | Remember the structure and row counts of a database |
| `dev db diff <name>` | Show what changed since the mark |
| `dev db check <name>` | Look for large autoloaded options, expired transients, orphaned metadata, missing primary keys, MyISAM, old `utf8` and indexes that are not needed |
| `dev db slow on [seconds]` | Record queries that take this long or longer. Default: `0.1`. `0` records every query |
| `dev db slow [name]` | Show recorded queries, grouped by pattern |
| `dev db slow off` / `clear` | Stop recording / empty the list |

`<name>` is a site or a database. Add `--json` for output that scripts and AI assistants can read.

**Did my migration work?** Set a mark, run it, then compare:

```powershell
dev db mark shop
dev shell shop            # wp plugin activate..., php artisan migrate...
dev db diff shop
```

```
~ table wp_posts
    + column init_views  bigint(20) NOT NULL DEFAULT 0
    + index idx_views  INDEX (init_views)
+ table wp_init_chapters  (3 columns, 2 rows)
```

This also catches WordPress plugins whose `dbDelta()` failed without a message. The **Changes** tab on `http://db.test` does the same.

The **Check** tab does the same as `dev db check`. It only reads, and changes nothing by itself. Rows and query results can be exported as CSV, up to 100,000 rows.

Recording slow queries is off by default and turns itself off when MariaDB restarts. While it is off, nothing is recorded.

### Working on a copy of a live WordPress site

1. Create a local site: `dev wp shop`
2. Copy `wp-content` from the live site into `www\shop`
3. Export the live database, then import it with the address it had:

   ```powershell
   dev restore shop.sql.gz shop --url=https://shop.com --force
   ```

`--force` replaces the current database of the site, after saving it in `backup`. The old address is replaced everywhere, with `http` or `https` and with or without `www`, also inside serialized data. A different table prefix is set in `wp-config.php` for you.

You can also copy the complete live site into `www\shop` and run `dev sync` first. InitDev then offers to replace the live database login in `wp-config.php`.

### HTTPS

| Command | What it does |
|---|---|
| `dev https on` | Every site answers on `https://` as well as `http://` |
| `dev https on <site>` | Make `https://` the main address of a site and redirect `http://` to it |
| `dev https off <site>` | Make `http://` the main address again |
| `dev https off` | Turn HTTPS off and remove the certificate |
| `dev https status` | Show the current state |

HTTPS is off by default. Turn it on when you need browser features that require a secure page, such as the clipboard, service workers or the camera.

The first time, Windows asks whether to trust "InitDev Local CA". This certificate authority is created on your computer, its key stays in your Windows user profile, and it can only vouch for `.test` names, never for real websites. Restart the browser if it still shows a warning.

For WordPress, `dev https on <site>` backs up the database and then replaces the old address in it. For Laravel, it updates `APP_URL` in `.env`.

### Reading logs

Open `http://log.test` or run `dev logs open`. WordPress writes to `wp-content\debug.log`, Laravel to `storage\logs`, and PHP and Nginx to files shared by all sites. This page puts them together and shows the newest message first.

- **Repeated messages** are listed once, with how often and when they were written
- **Filter** by site or service, severity, and any text: a message, a file or a plugin
- **Click a message** for its stack trace, and copy it with one button
- **Only from now on** hides everything older. Reload the page you are working on, and only what it logs is left.
- **Clear** empties the logs you are looking at
- **Hide this message** is for messages you know and cannot fix, for example in a plugin of someone else. Hidden ones are remembered in your browser and can be shown again.
- **Open in VS Code** opens the file at the right line. Cursor, Windsurf and PhpStorm work too. InitDev uses the first one it finds. To choose, add `"editor": "cursor"` (`vscode`, `windsurf`, `phpstorm`) to `config\initdev.json` and run `dev restart`.

The same in PowerShell:

```powershell
dev logs shop --level=warning
dev logs shop --since=10m
dev logs clear shop
```

| Command | What it does |
|---|---|
| `dev logs [name]` | The newest 20 messages of everything, a site, or `initdev`, `nginx`, `mariadb`, `redis`, `php`, `php-8.4` |
| `--level=warning` | Only this severity and worse: `fatal`, `error`, `warning`, `notice`, `deprecated`, `info` |
| `--since=10m` | Only the last 10 minutes. Also `30s`, `2h`, `1d` |
| `--find="text"` / `--limit=50` / `--json` | Search / show more / output for scripts |
| `dev logs <name> -f` | Follow the log file as it grows |
| `dev logs clear [name]` | Empty all logs, or those of one site or service. Messages of other sites stay in the PHP and Nginx logs |

- WordPress writes a log only with `WP_DEBUG` and `WP_DEBUG_LOG` turned on in `wp-config.php`. `dev wp` turns them on. Without them, errors go to the PHP log and appear on the page too.
- PHP does not write down which site a message came from. InitDev finds it by the folder in the message. A message without a path is listed under PHP.
- Only the last 1 MB of a large log is read. Logs are read while the page is open, and nothing runs in the background.
- If you have a site of your own named `log`, use `http://localhost/log/`.

### Mail

Open `http://mail.test` or run `dev mail`. Every message sent with PHP's `mail()`, including WordPress, is kept on your computer instead of being delivered. You can read it as HTML, text or source, check the HTML at phone width, follow its links and save its attachments.

- **Folders:** all, unread, read, starred, with attachments, and one for each site that sent mail
- **Search** in the recipient, subject and text. Accents do not matter: `don hang` finds `Đơn hàng`.
- **Select several messages** to mark or delete them together
- **Download .eml** to open a message in a mail program, or copy its HTML. The page tells you when a message is so large that Gmail would cut it off.
- The newest 200 messages are kept, and every message you star. Press `/` to search and `Esc` to go back to the list.

**Windows notifications.** Choose "Turn on notifications" at the top right of the page and allow them when the browser asks. You then see each message as it arrives, even while you work in another window. Keep the page open in a tab, it may be in the background. The same button turns them off, and then a page in the background does nothing at all. Browsers allow notifications only on secure addresses, so from `http://mail.test` the button takes you to `http://localhost/mail/`, which is the same page.

- Sites made with `dev laravel` use it too. For an older Laravel project, copy the two `MAIL_` lines `MAIL_MAILER` and `MAIL_SENDMAIL_PATH` from a new one.
- **Mail sent through an SMTP server is not caught and may really be delivered.** This includes SMTP plugins for WordPress and most Node.js apps. Turn off the SMTP plugin on a copy of a live site.
- If you have a site of your own named `mail`, use `http://localhost/mail/`.
- To use a mail server or program instead, set `SMTP` or `sendmail_path` in `config\php\custom.ini`.

### Claude Code and other AI assistants

```powershell
dev ai
```

This writes `www\CLAUDE.md`, which Claude Code reads in every project inside `www`. It explains the `.test` addresses, the database login and the useful commands, and asks the assistant to check with you before it removes anything. An existing `CLAUDE.md` keeps its text. Run the command again after moving InitDev.

For projects outside `www`, or another assistant, copy the text of `dev ai --print` into its instruction file.

`dev`, `php`, `composer`, `wp` and `mysql` also work in Git Bash, which Claude Code uses on Windows when Git is installed.

### Start with Windows

```powershell
dev autostart on            # Nginx, PHP, MariaDB and Redis
dev autostart on api        # also run the "api" app in the background
dev autostart off
```

## Node.js and Python apps

```powershell
dev node api --path D:\code\api
dev run api
```

InitDev passes the port in the `PORT` environment variable. If the app opens a different port, InitDev detects it and updates the domain.

Some frameworks reject unknown host names in development. Allow `.test` in the project:

- **Vite:** `server: { allowedHosts: ['.test'] }`
- **Next.js:** `allowedDevOrigins: ['*.test']`
- **Django:** add `'.test'` to `ALLOWED_HOSTS`

## Customization

InitDev regenerates its own configuration files. Put your changes in these files, create them if needed, then run `dev sync` (`dev restart` for MariaDB):

| File | Purpose |
|---|---|
| `config\php\custom.ini` | PHP settings for all versions |
| `config\php\8.4.ini` | PHP settings for one branch |
| `config\nginx\custom\<site>.conf` | Extra Nginx rules for one site |
| `config\mariadb-custom.ini` | Extra MariaDB settings |

Nginx does not read `.htaccess`. InitDev already handles WordPress permalinks and Laravel routes. Rewrite any other rules as Nginx rules in the site's `.conf` file.

The default PHP time zone is UTC. To change it, run `dev php set timezone Asia/Ho_Chi_Minh`. Values in `custom.ini` win over `dev php set`.

## Folder layout

```
InitDev
|- core\       InitDev itself
|- www\        your projects
|- data\       MariaDB data, one folder per version
|- backup\     database exports, removed sites
|- config\     settings and generated configuration
|- bin\        downloaded programs
|- logs\
```

To move InitDev, run `dev stop`, move the folder, then run `dev.cmd setup` in the new location. Do the same after reinstalling Windows. If you moved it, also correct `MAIL_SENDMAIL_PATH` in the `.env` of your Laravel sites.

## Troubleshooting

| Problem | What to try |
|---|---|
| Something is wrong and you don't know what | `dev status`, then `dev logs` |
| "Another program is using a port" | The message names the program. Close it and run `dev start` again. |
| A `.test` address is not found | Run `dev sync` and accept the administrator prompt |
| `initdev.test`, `mail.test`, `db.test` or `log.test` is not found after an update | Run `dev sync` once, or start from `http://localhost` |
| "413 Request Entity Too Large" | `dev php set upload 2G` |
| "This app is not running" page | `dev run <name>` |
| The browser does not trust `https://` | `dev https on`, choose Yes, then restart the browser |
| Blank page or error 500 | `http://log.test`, or `dev logs <name> --level=error` |
| `dev` is not recognized | Open a new PowerShell window |

## Security

InitDev is for local development only. Never use it as a public server.

- All services listen on the local computer only, not on your network.
- The MariaDB `root` user has no password, and new WordPress sites use `admin` / `admin`.
- `initdev.test`, `mail.test`, `db.test` and `log.test` answer on this computer only, and only under their own names and `localhost`. `db.test` can read every database in InitDev.
- The home page can only run a fixed list of InitDev commands, with checked names and values. It never accepts a command line, and other websites cannot send requests to it.
- Redis 5 for Windows is an old, unofficial port. It is fine for testing a cache, not for production.

Setup downloads components over HTTPS from their publishers. It checks SHA-256 for PHP, and for MariaDB when the publisher provides it, and verifies Microsoft's signature on the Visual C++ Runtime.

## Uninstall

If HTTPS is on, first run `dev https off <site>` for each site listed by `dev https status`, then `dev https off`. This also removes the certificate from Windows. Then:

```powershell
dev autostart off
dev stop
```

Save anything you need from `www` and `backup`, then delete the InitDev folder. To clean up completely, also remove:

- the three InitDev entries in your user `PATH`, and the `INITDEV_ROOT` variable
- the lines between `# InitDev BEGIN` and `# InitDev END` in `C:\Windows\System32\drivers\etc\hosts`

## Contributing

Bug reports and pull requests are welcome. For a bug, please include your Windows version, the command you ran, and the output of `dev status` and `dev logs`.

The code must keep working in Windows PowerShell 5.1.

## Credits

Created and maintained by **[Init HTML](https://inithtml.com)** ([@brokensmile2103](https://github.com/brokensmile2103)).

InitDev stands on these projects, which it downloads but does not include:
[Nginx](https://nginx.org/), [PHP](https://www.php.net/), [MariaDB](https://mariadb.org/), [Redis for Windows by tporadowski](https://github.com/tporadowski/redis), [Composer](https://getcomposer.org/), [WP-CLI](https://wp-cli.org/), [WordPress](https://wordpress.org/) and the [Microsoft Visual C++ Redistributable](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist). Each one has its own license.

## License

[MIT](LICENSE) © 2026 Init HTML
