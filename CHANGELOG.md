# Changelog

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
