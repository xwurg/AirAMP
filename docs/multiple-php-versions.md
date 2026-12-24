# Managing Multiple PHP Versions

Unlike MAMP Free (which caps you to two bundled PHP versions and locks per-site PHP behind MAMP PRO), **AirAMP lets you install and run unlimited PHP versions simultaneously**.

---

## 1. Install Any PHP Version in One Click

Open **PHP Versions**:
- By default, **Available Downloads** shows the latest release of every active branch (`8.5.x`, `8.4.x`, `8.3.x`, `8.2.x`, `8.1.x`, `8.0.x`, `7.4.x`, and future releases as StaticPHP publishes them).
- Check **All Patch Releases** to view and install any specific patch version.
- Use the search box to filter quickly by version number.

---

## 2. Automatic Patch Updates

AirAMP automatically checks for newer patch iterations on launch and every 12 hours while open in the Menu Bar:
- With **Settings → Auto-update PHP patch releases** enabled (default), installed branches stay on their latest patch (e.g. `8.5.14 → 8.5.15`) without ever unexpectedly jumping minor branches (`8.4 → 8.5`).
- Your custom `php.ini` settings, active PHP selection, pinned Virtual Hosts, and `~/.local/bin/php` symlink are all migrated automatically.
- Prefer to pin an exact patch version? Turn off **Auto-update PHP patch releases** in **Settings** — an optional **Update to X.Y.Z** button will appear in **PHP Versions** whenever you want to update manually.

---

## 3. Bring Your Own PHP (Homebrew, MAMP, or Custom)

AirAMP automatically discovers PHP installations from:
- AirAMP Managed installs (`~/Library/Application Support/AirAMP/php/`)
- Homebrew (`/opt/homebrew/opt/php*` & `/usr/local/opt/php*`)
- Existing MAMP installations (`/Applications/MAMP/bin/php/*`)
- System PHP (`/usr/bin/php`)

To register any other build (Nix, MacPorts, Herd, custom compilation), click **`+` (Add Custom Binary)** in the **PHP Versions** toolbar and pick your `php` CLI and optional `php-fpm` paths. Even CLI-only PHP binaries work seamlessly via AirAMP's managed loopback proxy fallback.

---

## 4. Run Different PHP Versions Per Site Simultaneously

1. Open the **Sites** tab.
2. On any site row, click the inline **PHP selector pill** and choose either **Global Default** or any specific installed PHP version.
3. AirAMP spawns an isolated `php-fpm` Unix socket pool per PHP version used and routes each Apache `<VirtualHost>` via `mod_proxy_fcgi`.

For example, you can run:
- `legacy-crm.test` on **PHP 7.4**
- `shop.test` on **PHP 8.2**
- `api.test` on **PHP 8.5**

— all at the exact same time.

---

## 5. Editing `php.ini`

Click **php.ini** on any installed PHP version to open the per-version editor:
- **Quick Settings**: Adjust `memory_limit`, `upload_max_filesize`, `post_max_size`, `max_execution_time`, `error_reporting`, `date.timezone`, `display_errors`, and `opcache.enable`.
- **Raw php.ini**: Edit the full file directly (your comments and custom directives are preserved).
- Click **Save & Reload** to apply changes immediately.

---

## 6. Using AirAMP's PHP in Your Terminal

On the **Dashboard**, click **Use in Terminal** next to your active PHP version. AirAMP symlinks `~/.local/bin/php` to the active PHP CLI binary.

Ensure `~/.local/bin` is on your `PATH` in `~/.zshrc`:
```bash
export PATH="$HOME/.local/bin:$PATH"
```

Verify with:
```bash
php -v
```
