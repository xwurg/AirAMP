# Virtual Hosts & Local HTTPS

Create unlimited local websites with custom domains (like `myapp.test`), dedicated ports, `.htaccess` rewriting (Laravel, WordPress, Symfony), and automatic local SSL certificates.

---

## 1. Creating a Site

1. Go to the **Sites** tab and click **`+`** in the toolbar.
2. Fill in:
   - **Site Name**: Friendly label (e.g. `My Laravel App`)
   - **Hostname**: Custom local domain (e.g. `myapp.test`, `blog.local`, or `localhost`)
   - **Document Root**: Path to your project root (or `public/` folder for Laravel/Symfony)
   - **PHP Version**: Keep **Use Global Default PHP** or pin a dedicated PHP version
   - **Dedicated Port** *(optional)*: Assign a unique port like `8081` so you can access `http://localhost:8081` without editing `/etc/hosts`
   - **Enable Local HTTPS**: Serves your site over HTTPS using AirAMP's auto-generated SAN certificate
3. Click **Create Site**. If Apache is running, AirAMP validates the generated config with `/usr/sbin/httpd -t` and reloads automatically.

---

## 2. Syncing `/etc/hosts` in One Click

Whenever you add a custom domain (like `myapp.test`), AirAMP checks `/etc/hosts` and displays a banner at the top of the **Sites** tab listing any unmapped hostnames.

Click **Sync /etc/hosts** — macOS asks for administrator permission once and updates a clean, isolated block in `/etc/hosts`:

```text
# BEGIN AirAMP
127.0.0.1	myapp.test
# END AirAMP
```

AirAMP never modifies your other `/etc/hosts` entries and automatically flushes the macOS DNS cache (`dscacheutil -flushcache`).

> **Zero-config alternative:** Modern browsers resolve `*.localhost` (like `myapp.localhost`) to `127.0.0.1` automatically without touching `/etc/hosts`!

---

## 3. Local HTTPS (Self-Signed SAN SSL)

When **Enable Local HTTPS** is turned on in **Settings** (enabled by default):
- AirAMP automatically generates a 2048-bit RSA self-signed certificate via `/usr/bin/openssl` with Subject Alternative Names (SANs) covering `localhost`, `127.0.0.1`, `::1`, and every enabled site's hostname.
- Certificates live cleanly at:
  `~/Library/Application Support/AirAMP/ssl/airamp.crt`

### Trusting the Local Certificate in macOS (Optional)
To remove the browser's self-signed warning for local dev:
1. Open **Keychain Access** (`⌘ Space → Keychain Access`).
2. Drag `~/Library/Application Support/AirAMP/ssl/airamp.crt` into the **login** keychain.
3. Double-click **localhost** → expand **Trust** → set **When using this certificate** to **Always Trust**.

---

## 4. Frameworks & `.htaccess` Support

Every AirAMP Virtual Host is configured out of the box with:
- `mod_rewrite` enabled
- `AllowOverride All` (full `.htaccess` support)
- `CGIPassAuth On` (`Authorization: Bearer ...` headers pass through PHP-FPM cleanly for REST APIs & Laravel Sanctum/Passport)
- `Options Indexes FollowSymLinks MultiViews`
