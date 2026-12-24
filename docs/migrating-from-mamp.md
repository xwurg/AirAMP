# Migrating from MAMP / MAMP PRO

AirAMP was designed from day one as a **free, open-source, lightweight, zero-limitation replacement for MAMP and MAMP PRO** on macOS.

---

## Feature Comparison

| Feature | MAMP Free | MAMP PRO (Paid) | **AirAMP (Open Source)** |
| :--- | :---: | :---: | :---: |
| Price | Free | Paid license + paid upgrades | **100% Free (MIT)** |
| App Footprint | ~800 MB+ | ~1 GB+ | **~4 MB native SwiftUI** |
| Unlimited PHP Versions | Limited (2 bundled) | Limited to bundled list | **Unlimited (7.4 – 8.5+ live downloads & custom)** |
| Different PHP Version Per Site | No | Yes | **Yes (simultaneous PHP-FPM pools)** |
| Unlimited Virtual Hosts | No (1 host) | Yes | **Yes** |
| Local HTTPS / SSL | No | Yes | **Yes (auto-generated SAN certs)** |
| Auto-Update PHP Patch Releases | Manual | Manual | **Automatic (preserving php.ini & sites)** |
| phpMyAdmin | Included | Included | **One-click install & auto-configured** |
| Native macOS Liquid Glass UI | Legacy UI | Legacy UI | **Native macOS 26 Liquid Glass + Menu Bar** |
| Touches `/etc/apache2`? | No | Modifies system | **Never (fully isolated)** |

---

## 3-Minute Migration Checklist

1. **Stop MAMP** so ports `8888` and `8889` are free (AirAMP uses the exact same default ports!).
2. **Reuse Existing MAMP PHP Versions (Optional)**: If MAMP is still installed in `/Applications/MAMP`, AirAMP automatically detects its PHP binaries alongside StaticPHP & Homebrew builds.
3. **Point to Your Sites**:
   - Set your default Document Root on the **Dashboard** (e.g. `/Applications/MAMP/htdocs` or `~/Sites`), **or**
   - Add each project as its own Virtual Host in the **Sites** tab with its own domain and PHP version.
4. **Export & Import Databases**:
   - Export your databases as `.sql` dumps from MAMP's phpMyAdmin.
   - Start AirAMP's MySQL server, open AirAMP's **phpMyAdmin**, and import the `.sql` files (same `127.0.0.1:8889`, `root` / `root` credentials — no `.env` changes required!).
