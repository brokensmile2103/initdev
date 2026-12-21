# Changelog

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
