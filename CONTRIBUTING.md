# Contributing to AirAMP

Thank you for helping make **AirAMP** the cleanest, fastest open-source alternative to MAMP on macOS!

## Development Setup

### Requirements
- macOS 26.0+ (Apple Silicon or Intel)
- Apple Command Line Tools (`xcode-select --install`) or Xcode

### Running Tests

```bash
swift test
```

> **Note for macOS 27 Command Line Tools without full Xcode:**
> ```bash
> SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
>   swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
> ```

### Building the `.app` Bundle

```bash
./Scripts/build_app.sh
open build/AirAMP.app
```

## Project Layout

```text
Sources/AirAMP/
├── AirAMPApp.swift              # App lifecycle & SwiftUI Window scene
├── Models/                      # AppConfig, PHPVersion, VirtualHost, ServiceStatus
├── Services/
│   ├── ApacheManager.swift      # Isolated Apache 2.4 config, multi-PHP FPM & SSL
│   ├── DatabaseManager.swift    # MySQL/MariaDB detection, portable installer & phpMyAdmin
│   ├── DirectoryLayout.swift    # ~/Library/Application Support/AirAMP + WebStart & PDO driver
│   ├── HostsFileManager.swift   # /etc/hosts # BEGIN AirAMP block sync
│   ├── LogTailer.swift          # Fast log file reader
│   ├── PHPManager.swift         # Live StaticPHP catalog, installer, php.ini & CLI symlink
│   └── ProcessRunner.swift      # Non-blocking async Process & daemon lifecycle
├── State/
│   └── AppState.swift           # @MainActor coordinator
└── Views/                       # Aerial macOS 26 Liquid Glass SwiftUI views + NSStatusItem menu bar
```

## Pull Request Guidelines

- Keep the app **light, native, and zero-dependency** (pure Swift / SwiftUI / AppKit + built-in macOS tools).
- Add or update Swift Testing coverage in `Tests/AirAMPTests/AirAMPTests.swift` for service or config changes.
- Verify `httpd -t` passes via `swift test` whenever touching Apache config generation.
- Keep user data completely isolated inside `~/Library/Application Support/AirAMP` — never mutate `/etc/apache2`.
