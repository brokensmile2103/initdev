# Changelog

## 1.5.0 - 2026-12-31

### Added

- The home page `http://initdev.test` lists your sites, with links to the site, WordPress admin, database and logs. Add a site (WordPress, Laravel, PHP or an app on a port), change its PHP version, remove it or refresh the list without leaving the browser.
- Keyboard shortcuts with `Alt` on the home, mail, database and log pages. They stay clear of the shortcuts of Chrome, Edge and Firefox. `Alt+/` shows the list.
- Log page: number of messages next to the number of errors for every site and service, hide messages you know, open the file at the right line in VS Code, Cursor, Windsurf or PhpStorm
- Database page: check a database for large autoloaded options, expired transients, orphaned metadata, tables without a primary key, MyISAM, old `utf8` and indexes that are not needed. Export rows and query results as CSV, view a whole row, and pick recent queries.
- `dev db check <name>`: the same check in PowerShell, also with `--json`
- Mail page: download a message as `.eml`, copy its HTML, and a note when Gmail would cut it off

### Changed

- The links between the pages use `http://localhost` when the `.test` names are not in the hosts file yet

### Fixed

- The log page listed PHP versions that no site uses any more

## 1.4.0 - 2026-12-26

After updating, run `dev sync` once to add `log.test` to the hosts file.

### Added

- Log page at `http://log.test` (`dev logs open`): the messages of WordPress, Laravel, PHP, Nginx, apps and services in one place, newest first. Repeated messages are listed once with a count. Filter by site, severity or text, open the stack trace, copy it, or show only what is logged from now on. In English and Vietnamese.
- `dev logs clear [name]`: empties all logs, or those of one site or service. Clearing a site also removes its messages from the PHP and Nginx logs and keeps those of other sites.
- `dev logs` options: `--level`, `--since`, `--find`, `--limit` and `--json`

### Changed

- `dev logs <site>` also shows what PHP and Nginx logged for that site, with the newest message first
- `dev logs` without a name shows the newest problems of all sites and services. For the log of InitDev itself, use `dev logs initdev`.
- `dev ai` tells the assistant how to look for new errors after a fix. Run it again to refresh `www\CLAUDE.md`.

### Fixed

- Errors of the `dev db` tools were followed by a second, meaningless error line

## 1.3.0 - 2026-12-26

After updating, run `dev sync` once to add `initdev.test` and `db.test` to the hosts file.

### Added

- Home page at `http://initdev.test` and `http://localhost` (`dev open`), with links to the mail page, the database page and the documentation
- Database page at `http://db.test` (`dev db open`): databases and the sites that use them, tables with real row counts and sizes, rows, structure, queries, changes and slow queries. Read only, in English and Vietnamese.
- `dev db mark` and `dev db diff`: show exactly what a migration or plugin changed
- `dev db tables`: databases and tables with real row counts and sizes
- `dev db slow`: records slow queries while turned on, and groups them by pattern
- `dev db <name> "SELECT ..."`: runs a query, also from a file with `--file`
- `--json` for the `dev db` commands
- `dev ai`: writes `www\CLAUDE.md`, so that Claude Code knows how to use InitDev
- `dev`, `composer`, `wp`, `mysql`, `mysqldump` and `redis-cli` work in Git Bash

### Changed

- `dev db <name>` opens the command line in the database of that site
- MariaDB gets a read-only account, `initdev_ro`, the first time the database page or commands are used

## 1.2.0 - 2026-12-26

After updating, run `dev sync` once to add `mail.test` to the hosts file.

### Added

- Mail page at `http://mail.test` (`dev mail`): shows the email sent by PHP, WordPress and new Laravel sites instead of delivering it. In English and Vietnamese, with folders, search, stars, a folder for each site and optional Windows notifications.
- `dev php`, `dev php set`, `dev php reset`: upload size, run time, memory, input variables and time zone
- `dev remove <name> [--db]`: removes a site, keeping its files and a database export in `backup`
- `dev restore <file> <site> --url=<old address>`: imports the database of a live WordPress site and changes its address
- `dev restore` reads `.sql.gz`
- `dev backup --db=<name>`: exports one database
- `dev logs -f` follows a log, and `dev logs <site>` shows the log of a WordPress or Laravel site
- `dev clean`: deletes old versions and shortens large logs

### Changed

- **Email from PHP's `mail()` is now caught.** Sites that really send mail with `SMTP` or `sendmail_path` in `custom.ini` keep doing so.
- `dev sync` applies changes in `config\php\*.ini`, restarting only PHP
- The Nginx upload limit follows the PHP settings, including `custom.ini`
- Logs larger than 10 MB are shortened when InitDev starts

### Fixed

- Option values with a colon, such as `--cmd="npm run dev:web"`, could be cut at the colon
- A new site no longer takes over the PHP version and HTTPS setting of a removed site with the same name
- The folder in which `dev start` or `dev.cmd setup` was run could not be deleted while InitDev was running
- `dev restore` put a dump containing `USE` into the database named in the dump instead of the one asked for

## 1.1.0 - 2026-12-21

### Added

- `dev update self`: updates InitDev from GitHub Releases, with SHA-256 verification, a saved copy of the current version, and automatic rollback if the services do not come back
- `dev update self --rollback`: returns to the previous version
- `dev https on | off | status`: optional HTTPS for all sites, using a local certificate authority that is restricted to `.test`
- `dev https on <site>`: makes `https://` the main address of a site, including the WordPress database and Laravel's `APP_URL`

### Changed

- `dev.cmd setup` saves the previous InitDev when it installs over an existing folder, and restarts the services if they were running
- `dev list` and `dev open` use the main address of each site

## 1.0.0 - 2026-12-21

First public release.

- Nginx, PHP (FastCGI), MariaDB and Redis run by one background supervisor that restarts anything that crashes
- `.test` domains for every folder in `www`
- One-command WordPress and Laravel sites
- Reverse proxy for Node.js, Python and other apps, with WebSocket support
- A different PHP version per site, side by side
- MariaDB upgrades on a copy of the data, with automatic backup and rollback
- Silent start with Windows
- Database backup and restore, including MySQL 8 dumps
