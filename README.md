<div align="center">

<img src="docs/images/logo.png" alt="AirAMP Logo" width="112" height="112" />

# AirAMP

**A lightweight, free, open-source local Apache, PHP & MySQL environment for macOS.**

*Unlimited PHP versions · Simultaneous per-site PHP · Unlimited Virtual Hosts · Local HTTPS · MySQL & phpMyAdmin · Bundled Apache 2.4 · Lightweight native SwiftUI app*

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-007AFF?style=flat-square&logo=apple&logoColor=white)](https://github.com/xwurg/AirAMP)
[![SwiftUI](https://img.shields.io/badge/Built%20with-SwiftUI%20%26%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-16A34A?style=flat-square)](LICENSE)

<br />

<img src="docs/images/dashboard.png" alt="AirAMP Dashboard — Native macOS Liquid Glass" width="880" />

</div>

---

## Overview

**AirAMP** is a native SwiftUI local web stack for macOS designed to stay fast, minimal, and free of artificial limits. Built as an open-source alternative to traditional macOS AMP bundles like MAMP, it ships with its own self-contained Apache 2.4 binary (so folders on Desktop, Documents, and Downloads work seamlessly with macOS Privacy permissions) alongside on-demand PHP and MySQL runtimes — keeping everything cleanly isolated inside `~/Library/Application Support/AirAMP`.

### Feature Comparison

| Feature | MAMP (Free) | MAMP PRO | **AirAMP** |
| :--- | :---: | :---: | :---: |
| **License** | Freeware | Commercial | **Open Source (MIT)** |
| **App Footprint** | ~800 MB+ | ~1 GB+ | **~19 MB (SwiftUI + Apache 2.4 + phpMyAdmin)** |
| **PHP Versions** | 2 bundled | Bundled list | **Unlimited (PHP 7.4 – 8.5+ on demand & custom)** |
| **Simultaneous Per-Site PHP** | — | Yes | **Yes (isolated PHP-FPM Unix sockets)** |
| **Virtual Hosts (Sites)** | 1 | Unlimited | **Unlimited** |
| **Local HTTPS / SSL** | — | Yes | **Yes (auto-generated SAN certs)** |
| **Automatic PHP Patch Updates** | Manual | Manual | **Automatic (preserves `php.ini` & sites)** |
| **phpMyAdmin** | Included | Included | **Pre-bundled & auto-configured (`/phpMyAdmin/`)** |
| **Homebrew Required** | No | No | **No** |
| **macOS UI** | Classic | Classic | **Native macOS 26 Liquid Glass + Menu Bar** |

---

## Key Features

- **Unlimited PHP Versions with Zero Dependencies**
  - One-click download & install of **PHP 7.4 through 8.5+** (and future releases automatically) from [StaticPHP](https://static-php.dev), pre-bundled with 50+ extensions (`pdo_mysql`, `pdo_sqlite`, `pdo_pgsql`, `gd`, `mbstring`, `curl`, `zip`, `openssl`, `redis`, `apcu`, `opcache`, `bcmath`, `soap`, etc.).
  - Automatic patch updates within your installed minor branches (`8.5.14 → 8.5.15`) that preserve your custom `php.ini`, active selection, pinned sites, and `~/.local/bin/php` CLI symlink.
  - Auto-discovers **Homebrew**, **MAMP**, and **System** PHP installations — or register any custom `php` / `php-fpm` binary on disk.
  - Built-in visual & raw **`php.ini` editor** per PHP version with instant Save & Reload.
- **Unlimited Virtual Hosts & Local HTTPS**
  - Ships with a self-contained **Apache 2.4** (`airamp-httpd` with OpenSSL 3.5 & all core modules compiled in) in a completely isolated config folder (`~/Library/Application Support/AirAMP`) — never modifies `/etc/apache2` and works seamlessly with folders on Desktop, Documents, and Downloads.
  - Run **multiple PHP versions simultaneously** across different sites via `mod_proxy_fcgi` + per-version `php-fpm` Unix sockets (with automatic proxy fallback for CLI-only PHP binaries).
  - Full `.htaccess`, `mod_rewrite`, and `CGIPassAuth On` support for Laravel, WordPress, Symfony, and Drupal.
  - One-click `/etc/hosts` sync (`# BEGIN AirAMP` block) and auto-generated local SAN SSL certificates.
- **Portable MySQL / MariaDB & Pre-Bundled phpMyAdmin**
  - Auto-detects Homebrew or System MariaDB/MySQL, or downloads & extracts a rootless **portable MySQL 8.4 LTS** instance in one click.
  - **Pre-bundled phpMyAdmin** (all-languages) served directly at `http://localhost:8888/phpMyAdmin/` with automatic `config` authentication, `bootstrap` theme, and a built-in PDO-MySQL driver (`DbiPdoMysql.php`) so phpMyAdmin works out of the box even on PHP builds without `mysqli`.
- **Aerial WebStart Dashboard & Live Logs**
  - Built-in WebStart (`/_airamp/`) with live Apache, PHP, and Database status pills, click-to-copy credentials & `.env`, PDO snippet, and searchable PHP extension list.
  - Real-time log viewer for AirAMP, Apache Error/Access, PHP Error, and Database logs.
  - Native AppKit `NSStatusItem` Menu Bar controller that works across **every macOS Desktop Space and fullscreen app**.

<div align="center">
  <img src="docs/images/webstart.png" alt="AirAMP WebStart Dashboard" width="880" />
  <br />
  <sub>Built-in AirAMP WebStart Dashboard (<code>http://localhost:8888/_airamp/</code>)</sub>
</div>

---

## Quick Start

### Option 1: Download Pre-built Release (Apple Silicon, macOS 26+)

1. Download the latest **`AirAMP-x.y.z-macos-arm64.zip`** from [**GitHub Releases**](https://github.com/xwurg/AirAMP/releases).
2. Unzip and drag **`AirAMP.app`** to your `/Applications` folder.
3. Because AirAMP is ad-hoc signed (open-source, without a paid Apple Developer ID), macOS Gatekeeper may ask you to confirm on first launch — either run `xattr -cr /Applications/AirAMP.app` or right-click → **Open** (or **System Settings → Privacy & Security → Open Anyway**).

### Option 2: Build & Run from Source

Requires **macOS 26.0+** and Apple Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/xwurg/AirAMP.git
cd AirAMP
./Scripts/build_app.sh
cp -R build/AirAMP.app /Applications/
open /Applications/AirAMP.app
```

1. Open **PHP Versions** and click **Install** next to any PHP version(s) you want (e.g. `8.5`, `8.4`, `8.2`, `7.4`).
2. Click **Start Stack** on the **Dashboard** (default ports: Apache `8888`, HTTPS `8443`, MySQL `8889`).
3. Click **WebStart** to verify your environment or **phpMyAdmin** (`http://localhost:8888/phpMyAdmin/`) to manage your databases.

---

## Tutorials & Guides

| Guide | What You'll Learn |
| :--- | :--- |
| [**Getting Started**](docs/getting-started.md) | Installing AirAMP, picking your first PHP version, ports & credentials |
| [**Multiple PHP Versions**](docs/multiple-php-versions.md) | Installing any PHP version, per-site PHP, `php.ini` editing, Terminal CLI, auto-updates |
| [**Virtual Hosts & Local HTTPS**](docs/virtual-hosts-and-https.md) | Custom `.test` domains, `/etc/hosts` sync, dedicated ports, trusting local SSL certs |
| [**Database & phpMyAdmin**](docs/database-and-phpmyadmin.md) | Portable MySQL 8.4, Homebrew MariaDB, auto-configured phpMyAdmin, PDO & `.env` |
| [**Migrating from MAMP**](docs/migrating-from-mamp.md) | Feature comparison & 3-minute migration checklist |

---

## Architecture

Everything stays cleanly isolated inside `~/Library/Application Support/AirAMP/`:

```mermaid
flowchart LR
    UI["AirAMP.app<br/>(SwiftUI + NSStatusItem)"]
    Apache["Bundled Apache 2.4<br/>(airamp-httpd)"]
    FPM1["PHP-FPM 8.5 Pool<br/>(Unix Socket)"]
    FPM2["PHP-FPM 8.2 Pool<br/>(Unix Socket)"]
    DB["Isolated MySQL / MariaDB<br/>(127.0.0.1:8889)"]
    WS["WebStart & phpMyAdmin<br/>(/_airamp/)"]

    UI --> Apache
    UI --> FPM1
    UI --> FPM2
    UI --> DB
    Apache -->|mod_proxy_fcgi| FPM1
    Apache -->|mod_proxy_fcgi| FPM2
    Apache --> WS
    FPM1 --> DB
    FPM2 --> DB
```

---

## Running Tests

AirAMP ships with Swift Testing unit tests covering live Apache syntax validation (`/usr/sbin/httpd -t`), OpenSSL SAN certificate generation, StaticPHP catalog parsing, PHP patch update detection, `php.ini` round-tripping, MySQL download discovery, and `/etc/hosts` block management:

```bash
swift test
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for Command Line Tools flags and development notes.

---

## License

Released under the [MIT License](LICENSE).

<sub>Disclaimer: AirAMP is an independent open-source project and is not affiliated with, endorsed by, or sponsored by MAMP GmbH. MAMP and MAMP PRO are trademarks of their respective owners.</sub>
