# Database Server & phpMyAdmin

AirAMP runs a completely isolated local **MySQL** or **MariaDB** instance (storing data inside `~/Library/Application Support/AirAMP/db/data/`) alongside an auto-configured **phpMyAdmin** web UI.

---

## 1. Setting Up MySQL / MariaDB

Open the **Database** tab:

### Option A — One-Click Portable MySQL (No Homebrew Needed)
If no MySQL or MariaDB installation is found on your Mac, click **Install Portable MySQL**:
- AirAMP discovers the latest official MySQL 8.4 LTS release for your Mac architecture (`arm64` or `x86_64`), downloads the official package, and extracts it rootlessly into `~/Library/Application Support/AirAMP/db/bin/`.
- On first start, AirAMP initializes an isolated data directory with default MAMP credentials (`root` / `root`) on port `8889`.

### Option B — Use Existing Homebrew / System MariaDB or MySQL
AirAMP automatically detects:
- Homebrew MariaDB (`brew install mariadb`)
- Homebrew MySQL (`brew install mysql` or `mysql@8.4`)
- Official `/usr/local/mysql` or MAMP MySQL binaries
- Any custom binary folder selected via **Settings → Custom MySQL / MariaDB Directory**

---

## 2. Opening phpMyAdmin (Pre-Bundled)

1. **phpMyAdmin (all-languages)** comes **pre-bundled inside `AirAMP.app`** and is automatically extracted into `webstart/phpmyadmin/` on first launch with a fully configured `config.inc.php`:
   - Automatic `config` auth with instant login (`127.0.0.1:<mysqlPort>`, `root` / `<password>`)
   - Auto-generated `blowfish_secret` & writable `TempDir`
   - Clean `bootstrap` theme
   - Built-in **PDO-MySQL driver** (`DbiPdoMysql.php`) so phpMyAdmin runs seamlessly even on StaticPHP builds that bundle `pdo_mysql` without `mysqli` (while still using native `mysqli` automatically when present!).
2. Click **phpMyAdmin** from the Database tab, Dashboard, Menu Bar, or WebStart — or visit `http://localhost:8888/phpMyAdmin/` directly.
3. You can also click **Reinstall phpMyAdmin** in the **Database** tab anytime to pull a newer release from phpmyadmin.net.

---

## 3. Connecting From Your PHP Apps

Click **Copy .env** on the **Database** tab (or on WebStart) to copy ready-to-paste Laravel/Symfony environment variables:

```env
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=8889
DB_USERNAME=root
DB_PASSWORD=root
```

Or connect directly with PDO:

```php
<?php
$pdo = new PDO(
    'mysql:host=127.0.0.1;port=8889;dbname=my_database;charset=utf8mb4',
    'root',
    'root',
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
);
```

---

## 4. SQLite Out of the Box

Every StaticPHP binary installed by AirAMP includes `pdo_sqlite` and `sqlite3` compiled in — zero setup required for SQLite-backed apps.
