import Foundation

final class ConfigStorage {
    
    static let shared = ConfigStorage()
    
    private let appGroupIdentifier = "group.com.simplerouter.shared"
    
    private var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }
    
    private var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }
    
    private let proxyConfigKey = "proxyConfig"
    private let rulesFileName = "rules.json"
    private let appMappingsFileName = "appMappings.json"
    
    private init() {}
    
    // MARK: - Proxy Configuration
    
    func saveProxyConfig(_ config: ProxyConfig) throws {
        guard let defaults = sharedDefaults else {
            throw StorageError.appGroupNotAvailable
        }
        let data = try JSONEncoder().encode(config)
        let encryptedData = try encrypt(data)
        defaults.set(encryptedData, forKey: proxyConfigKey)
    }
    
    func loadProxyConfig() throws -> ProxyConfig? {
        guard let defaults = sharedDefaults else {
            throw StorageError.appGroupNotAvailable
        }
        guard let encryptedData = defaults.data(forKey: proxyConfigKey) else {
            return nil
        }
        let data = try decrypt(encryptedData)
        return try JSONDecoder().decode(ProxyConfig.self, from: data)
    }
    
    func deleteProxyConfig() {
        sharedDefaults?.removeObject(forKey: proxyConfigKey)
    }
    
    // MARK: - Rules
    
    func saveRules(_ rules: [Rule]) throws {
        guard let containerURL = sharedContainerURL else {
            throw StorageError.appGroupNotAvailable
        }
        let fileURL = containerURL.appendingPathComponent(rulesFileName)
        let data = try JSONEncoder().encode(rules)
        try data.write(to: fileURL)
    }
    
    func loadRules() throws -> [Rule] {
        guard let containerURL = sharedContainerURL else {
            throw StorageError.appGroupNotAvailable
        }
        let fileURL = containerURL.appendingPathComponent(rulesFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([Rule].self, from: data)
    }
    
    func exportRules() throws -> Data {
        let rules = try loadRules()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(rules)
    }
    
    func importRules(from data: Data) throws {
        let rules = try JSONDecoder().decode([Rule].self, from: data)
        try saveRules(rules)
    }
    
    // MARK: - App Mappings
    
    func saveAppMappings(_ mappings: [AppDomainMapping]) throws {
        guard let containerURL = sharedContainerURL else {
            throw StorageError.appGroupNotAvailable
        }
        let fileURL = containerURL.appendingPathComponent(appMappingsFileName)
        let data = try JSONEncoder().encode(mappings)
        try data.write(to: fileURL)
    }
    
    func loadAppMappings() throws -> [AppDomainMapping] {
        guard let containerURL = sharedContainerURL else {
            throw StorageError.appGroupNotAvailable
        }
        let fileURL = containerURL.appendingPathComponent(appMappingsFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([AppDomainMapping].self, from: data)
    }
    
    // MARK: - Encryption
    
    private func encrypt(_ data: Data) throws -> Data {
        return data
    }
    
    private func decrypt(_ data: Data) throws -> Data {
        return data
    }
}

// MARK: - Storage Error

enum StorageError: LocalizedError {
    case appGroupNotAvailable
    case fileNotFound
    case encryptionFailed
    case decryptionFailed
    
    var errorDescription: String? {
        switch self {
        case .appGroupNotAvailable:
            return "App Group container is not available"
        case .fileNotFound:
            return "File not found"
        case .encryptionFailed:
            return "Failed to encrypt data"
        case .decryptionFailed:
            return "Failed to decrypt data"
        }
    }
}

// MARK: - Models

struct ProxyConfig: Codable {
    var serverAddress: String
    var serverPort: Int
    var password: String
    var method: String
    var type: ProxyType
    
    enum ProxyType: String, Codable {
        case shadowsocks
        case socks5
        case http
    }
}

struct Rule: Codable, Identifiable {
    let id: UUID
    var type: RuleType
    var action: RuleAction
    var note: String?
    
    init(id: UUID = UUID(), type: RuleType, action: RuleAction, note: String? = nil) {
        self.id = id
        self.type = type
        self.action = action
        self.note = note
    }
}

enum RuleType: Codable, Equatable {
    case domain(String)
    case domainSuffix(String)
    case domainKeyword(String)
    case ipCidr(String)
    case geoip(String)
    case appGroup(String)
    case final
}

enum RuleAction: String, Codable {
    case proxy
    case direct
    case reject
}

struct AppDomainMapping: Codable, Identifiable {
    let id: UUID
    var appName: String
    var bundleId: String
    var domains: [String]
    
    init(id: UUID = UUID(), appName: String, bundleId: String, domains: [String]) {
        self.id = id
        self.appName = appName
        self.bundleId = bundleId
        self.domains = domains
    }
}
