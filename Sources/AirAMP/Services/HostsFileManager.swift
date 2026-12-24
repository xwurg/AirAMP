import Foundation

enum HostsFileManager {
    static let hostsPath = "/etc/hosts"
    static let beginMarker = "# BEGIN AirAMP"
    static let endMarker = "# END AirAMP"

    static func requiredHostnames(from sites: [VirtualHost]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for site in sites where site.isEnabled && site.requiresHostsEntry {
            let host = site.serverName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !host.isEmpty && seen.insert(host).inserted {
                result.append(host)
            }
        }
        return result.sorted()
    }

    static func missingHostnames(from sites: [VirtualHost], hostsContent: String? = nil) -> [String] {
        let content = hostsContent ?? ((try? String(contentsOfFile: hostsPath, encoding: .utf8)) ?? "")
        let required = requiredHostnames(from: sites)
        guard !required.isEmpty else { return [] }

        var existingHosts = Set<String>()
        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { continue }
            for name in parts.dropFirst() {
                existingHosts.insert(String(name).lowercased())
            }
        }

        return required.filter { !existingHosts.contains($0) }
    }

    static func updatedHostsContent(existing: String, hostnames: [String]) -> String {
        var lines = existing.components(separatedBy: .newlines)

        // Strip previous AirAMP block if present
        if let startIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == beginMarker }),
           let endIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == endMarker }),
           startIdx <= endIdx {
            lines.removeSubrange(startIdx...endIdx)
        }

        // Trim trailing empty lines
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeLast()
        }

        let cleaned = Array(Set(hostnames.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }))
            .filter { !$0.isEmpty }
            .sorted()

        if !cleaned.isEmpty {
            if !lines.isEmpty { lines.append("") }
            lines.append(beginMarker)
            for host in cleaned {
                lines.append("127.0.0.1\t\(host)")
            }
            lines.append(endMarker)
        }

        return lines.joined(separator: "\n") + "\n"
    }

    static func syncHostsFile(for sites: [VirtualHost]) async throws {
        let existing = (try? String(contentsOfFile: hostsPath, encoding: .utf8)) ?? ""
        let required = requiredHostnames(from: sites)
        let updated = updatedHostsContent(existing: existing, hostnames: required)

        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("airamp-hosts-\(UUID().uuidString)")
        try updated.write(to: tmpFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let escapedTmp = tmpFile.path.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"/bin/cp \\\"\(escapedTmp)\\\" /etc/hosts && /usr/bin/dscacheutil -flushcache\" with administrator privileges"
        let res = try await ProcessRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", script])
        if !res.succeeded {
            throw NSError(
                domain: "AirAMP.HostsFile",
                code: Int(res.exitCode),
                userInfo: [NSLocalizedDescriptionKey: res.stderr.isEmpty ? "Administrator permission was cancelled." : res.stderr]
            )
        }
    }
}
