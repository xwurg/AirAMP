import Foundation

struct AppConfig: Codable, Equatable, Sendable {
    var httpPort: Int = 8888
    var httpsPort: Int = 8443
    var mysqlPort: Int = 8889
    var enableSSL: Bool = true
    var documentRoot: String
    var activePHPVersionID: String?
    var virtualHosts: [VirtualHost] = []
    var customPHPs: [CustomPHPRecord] = []
    var customMySQLBinDir: String?
    var autoStartServers: Bool = false
    var stopServersOnQuit: Bool = true
    var openWebStartOnStart: Bool = false
    var autoStartDatabase: Bool = true
    var autoUpdatePHP: Bool = true
    var mysqlRootPassword: String = "root"

    enum CodingKeys: String, CodingKey {
        case httpPort, httpsPort, mysqlPort, enableSSL, documentRoot
        case activePHPVersionID, virtualHosts, customPHPs, customMySQLBinDir
        case autoStartServers, stopServersOnQuit, openWebStartOnStart
        case autoStartDatabase, autoUpdatePHP, mysqlRootPassword
    }

    init(
        httpPort: Int = 8888,
        httpsPort: Int = 8443,
        mysqlPort: Int = 8889,
        enableSSL: Bool = true,
        documentRoot: String,
        activePHPVersionID: String? = nil,
        virtualHosts: [VirtualHost] = [],
        customPHPs: [CustomPHPRecord] = [],
        customMySQLBinDir: String? = nil,
        autoStartServers: Bool = false,
        stopServersOnQuit: Bool = true,
        openWebStartOnStart: Bool = false,
        autoStartDatabase: Bool = true,
        autoUpdatePHP: Bool = true,
        mysqlRootPassword: String = "root"
    ) {
        self.httpPort = httpPort
        self.httpsPort = httpsPort
        self.mysqlPort = mysqlPort
        self.enableSSL = enableSSL
        self.documentRoot = documentRoot
        self.activePHPVersionID = activePHPVersionID
        self.virtualHosts = virtualHosts
        self.customPHPs = customPHPs
        self.customMySQLBinDir = customMySQLBinDir
        self.autoStartServers = autoStartServers
        self.stopServersOnQuit = stopServersOnQuit
        self.openWebStartOnStart = openWebStartOnStart
        self.autoStartDatabase = autoStartDatabase
        self.autoUpdatePHP = autoUpdatePHP
        self.mysqlRootPassword = mysqlRootPassword
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        httpPort = try c.decodeIfPresent(Int.self, forKey: .httpPort) ?? 8888
        httpsPort = try c.decodeIfPresent(Int.self, forKey: .httpsPort) ?? 8443
        mysqlPort = try c.decodeIfPresent(Int.self, forKey: .mysqlPort) ?? 8889
        enableSSL = try c.decodeIfPresent(Bool.self, forKey: .enableSSL) ?? true
        documentRoot = try c.decode(String.self, forKey: .documentRoot)
        activePHPVersionID = try c.decodeIfPresent(String.self, forKey: .activePHPVersionID)
        virtualHosts = try c.decodeIfPresent([VirtualHost].self, forKey: .virtualHosts) ?? []
        customPHPs = try c.decodeIfPresent([CustomPHPRecord].self, forKey: .customPHPs) ?? []
        customMySQLBinDir = try c.decodeIfPresent(String.self, forKey: .customMySQLBinDir)
        autoStartServers = try c.decodeIfPresent(Bool.self, forKey: .autoStartServers) ?? false
        stopServersOnQuit = try c.decodeIfPresent(Bool.self, forKey: .stopServersOnQuit) ?? true
        openWebStartOnStart = try c.decodeIfPresent(Bool.self, forKey: .openWebStartOnStart) ?? false
        autoStartDatabase = try c.decodeIfPresent(Bool.self, forKey: .autoStartDatabase) ?? true
        autoUpdatePHP = try c.decodeIfPresent(Bool.self, forKey: .autoUpdatePHP) ?? true
        mysqlRootPassword = try c.decodeIfPresent(String.self, forKey: .mysqlRootPassword) ?? "root"
    }

    static func makeDefault(documentRoot: String) -> AppConfig {
        AppConfig(documentRoot: documentRoot)
    }
}
