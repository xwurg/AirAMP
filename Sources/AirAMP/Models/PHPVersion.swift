import Foundation

enum PHPSource: String, Codable, Equatable, Sendable {
    case managed = "Managed"
    case homebrew = "Homebrew"
    case mamp = "MAMP"
    case system = "System"
    case custom = "Custom"
}

struct InstalledPHPVersion: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String              // e.g. "managed-8.4.8", "homebrew-8.3", "custom-uuid"
    var version: String         // Full detected version, e.g. "8.4.8"
    var minorVersion: String    // e.g. "8.4"
    var cliPath: String         // Path to `php` CLI binary (may be empty if FPM-only)
    var fpmPath: String?        // Path to `php-fpm` binary (nil if CLI-only)
    var source: PHPSource
    var installDirectory: String
    var customLabel: String?

    var displayName: String {
        if let customLabel, !customLabel.isEmpty {
            return "\(customLabel) (\(version))"
        }
        return "PHP \(version)"
    }

    var shortLabel: String {
        "PHP \(version) · \(source.rawValue)"
    }

    var hasFPM: Bool {
        guard let fpmPath, !fpmPath.isEmpty else { return false }
        return FileManager.default.isExecutableFile(atPath: fpmPath)
    }

    var hasCLI: Bool {
        !cliPath.isEmpty && FileManager.default.isExecutableFile(atPath: cliPath)
    }

    var semverTuple: (Int, Int, Int) {
        Self.parseSemver(version)
    }

    static func parseSemver(_ raw: String) -> (Int, Int, Int) {
        let cleaned = raw.split(separator: "-").first.map(String.init) ?? raw
        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        let major = parts.count > 0 ? parts[0] : 0
        let minor = parts.count > 1 ? parts[1] : 0
        let patch = parts.count > 2 ? parts[2] : 0
        return (major, minor, patch)
    }

    static func minorString(from fullVersion: String) -> String {
        let parts = fullVersion.split(separator: ".")
        if parts.count >= 2 {
            return "\(parts[0]).\(parts[1])"
        }
        return fullVersion
    }
}

struct RemotePHPVersion: Identifiable, Equatable, Hashable, Sendable {
    let id: String              // e.g. "8.4.8-bulk"
    let version: String         // e.g. "8.4.8"
    let minorVersion: String    // e.g. "8.4"
    let channel: String         // "bulk" or "common"
    let cliURL: URL?
    let fpmURL: URL?

    var semverTuple: (Int, Int, Int) {
        InstalledPHPVersion.parseSemver(version)
    }

    var supportsFPM: Bool {
        fpmURL != nil
    }

    var supportsCLI: Bool {
        cliURL != nil
    }
}

struct PHPIniSettings: Equatable, Sendable {
    var memoryLimit: String = "512M"
    var uploadMaxFilesize: String = "128M"
    var postMaxSize: String = "128M"
    var maxExecutionTime: String = "120"
    var displayErrors: Bool = true
    var displayStartupErrors: Bool = true
    var errorReporting: String = "E_ALL"
    var timezone: String = TimeZone.current.identifier
    var opcacheEnable: Bool = true
}

struct CustomPHPRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var label: String
    var cliPath: String
    var fpmPath: String?
}
