import Foundation

struct VirtualHost: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var name: String                // Friendly display name, e.g. "My Laravel App"
    var serverName: String          // Hostname, e.g. "myapp.test" or "localhost"
    var documentRoot: String        // Absolute path to public/root folder
    var phpVersionID: String?       // nil = use global active PHP version
    var customPort: Int?            // nil = use global HTTP port; set to e.g. 8081 for dedicated port
    var enableSSL: Bool             // Serve over HTTPS as well
    var isEnabled: Bool
    var notes: String

    init(
        id: UUID = UUID(),
        name: String,
        serverName: String,
        documentRoot: String,
        phpVersionID: String? = nil,
        customPort: Int? = nil,
        enableSSL: Bool = false,
        isEnabled: Bool = true,
        notes: String = ""
    ) {
        self.id = id
        self.name = name
        self.serverName = serverName
        self.documentRoot = documentRoot
        self.phpVersionID = phpVersionID
        self.customPort = customPort
        self.enableSSL = enableSSL
        self.isEnabled = isEnabled
        self.notes = notes
    }

    func effectiveURL(defaultHTTPPort: Int, defaultHTTPSPort: Int) -> URL? {
        let scheme = enableSSL ? "https" : "http"
        let port = customPort ?? (enableSSL ? defaultHTTPSPort : defaultHTTPPort)
        let host = serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "localhost" : serverName
        if (scheme == "http" && port == 80) || (scheme == "https" && port == 443) {
            return URL(string: "\(scheme)://\(host)")
        }
        return URL(string: "\(scheme)://\(host):\(port)")
    }

    func httpURL(defaultHTTPPort: Int) -> URL? {
        let port = customPort ?? defaultHTTPPort
        let host = serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "localhost" : serverName
        if port == 80 {
            return URL(string: "http://\(host)")
        }
        return URL(string: "http://\(host):\(port)")
    }

    var requiresHostsEntry: Bool {
        let normalized = serverName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return !normalized.isEmpty
            && normalized != "localhost"
            && normalized != "127.0.0.1"
            && !normalized.hasSuffix(".localhost")
    }
}
