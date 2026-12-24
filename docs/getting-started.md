# Getting Started with AirAMP

Get a full local Apache + PHP + MySQL + phpMyAdmin environment running on macOS in under 2 minutes — no Homebrew, Docker, or MAMP PRO license required.

---

## 1. Install & Launch AirAMP

### Option A — Build from Source
```bash
git clone https://github.com/xwurg/AirAMP.git
cd AirAMP
./Scripts/build_app.sh
cp -R build/AirAMP.app /Applications/
open /Applications/AirAMP.app
```

### Option B — Download Release App
Move `AirAMP.app` into `/Applications` and launch it.

> **Tip:** AirAMP runs in your macOS Menu Bar even when you close the main window, and its native `NSStatusItem` dropdown works across all macOS Desktop Spaces and fullscreen apps.

---

## 2. Install Your First PHP Version

1. Open the **PHP Versions** tab in the sidebar.
2. Under **Available Downloads**, pick any PHP version you need (e.g. **PHP 8.5**, **8.4**, **8.3**, **8.2**, or **7.4**).
3. Click **Install**. AirAMP downloads self-contained `php` (CLI) and `php-fpm` binaries bundled with 50+ popular extensions (`pdo_mysql`, `pdo_sqlite`, `gd`, `mbstring`, `curl`, `zip`, `openssl`, `redis`, `opcache`, etc.) and activates it automatically.

---

## 3. Start Your Local Stack

1. Switch to **Dashboard** and click **Start Stack** (or click **Start Servers** from the Menu Bar icon).
2. Click **WebStart** to open `http://localhost:8888/_airamp/`.
3. Drop your project files into your Document Root (click **htdocs** to open it in Finder), or click **Choose…** to point to any folder on your Mac.

> **macOS Privacy Tip:** macOS restricts background daemons from reading `~/Desktop`, `~/Documents`, and `~/Downloads` until allowed. If macOS prompts *"AirAMP would like to access files in your Desktop folder"*, click **Allow** — or keep your web projects in `~/Sites` for frictionless access.

---

## 4. Default Ports & Credentials

| Service | Host | Default Port | Credentials |
| :--- | :--- | :--- | :--- |
| Apache HTTP | `localhost` | `8888` | — |
| Apache HTTPS | `localhost` | `8443` | Auto-generated local SSL cert |
| MySQL / MariaDB | `127.0.0.1` | `8889` | `root` / `root` |
| WebStart | `localhost` | `8888` | `http://localhost:8888/_airamp/` |
| phpMyAdmin | `localhost` | `8888` | `http://localhost:8888/_airamp/phpmyadmin/` |

You can switch between **MAMP Defaults (8888 / 8889)** and **Dev Ports (8080 / 3306)** in one click from **Dashboard → Port Presets** or customize any port in **Settings**.
