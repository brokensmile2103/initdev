# Changelog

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
