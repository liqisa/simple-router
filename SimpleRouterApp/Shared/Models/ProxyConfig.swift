import Foundation

enum ProxyType: String, Codable, CaseIterable {
    case shadowsocks = "shadowsocks"
    case socks5 = "socks5"
    
    var displayName: String {
        switch self {
        case .shadowsocks:
            return "Shadowsocks"
        case .socks5:
            return "SOCKS5"
        }
    }
}

enum ShadowsocksMethod: String, Codable, CaseIterable {
    case aes128Gcm = "aes-128-gcm"
    case aes256Gcm = "aes-256-gcm"
    case chacha20IetfPoly1305 = "chacha20-ietf-poly1305"
    case aes128Cfb = "aes-128-cfb"
    case aes256Cfb = "aes-256-cfb"
    case chacha20Ietf = "chacha20-ietf"
    
    var displayName: String {
        return rawValue.uppercased()
    }
}

struct ShadowsocksConfig: Codable, Equatable {
    var method: ShadowsocksMethod
    var password: String
    var plugin: String?
    var pluginOpts: String?
    
    init(method: ShadowsocksMethod = .aes256Gcm, password: String = "", plugin: String? = nil, pluginOpts: String? = nil) {
        self.method = method
        self.password = password
        self.plugin = plugin
        self.pluginOpts = pluginOpts
    }
}

struct SOCKS5Config: Codable, Equatable {
    var username: String?
    var password: String?
    
    init(username: String? = nil, password: String? = nil) {
        self.username = username
        self.password = password
    }
    
    var requiresAuth: Bool {
        return username != nil && password != nil
    }
}

struct ProxyConfig: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var type: ProxyType
    var server: String
    var port: UInt16
    var shadowsocksConfig: ShadowsocksConfig?
    var socks5Config: SOCKS5Config?
    var isEnabled: Bool
    var remarks: String?
    var createdAt: Date
    var updatedAt: Date
    
    init(
        id: UUID = UUID(),
        name: String = "",
        type: ProxyType = .shadowsocks,
        server: String = "",
        port: UInt16 = 0,
        shadowsocksConfig: ShadowsocksConfig? = nil,
        socks5Config: SOCKS5Config? = nil,
        isEnabled: Bool = true,
        remarks: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.server = server
        self.port = port
        self.shadowsocksConfig = shadowsocksConfig
        self.socks5Config = socks5Config
        self.isEnabled = isEnabled
        self.remarks = remarks
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    static func shadowsocks(
        name: String,
        server: String,
        port: UInt16,
        method: ShadowsocksMethod,
        password: String,
        plugin: String? = nil,
        pluginOpts: String? = nil,
        remarks: String? = nil
    ) -> ProxyConfig {
        return ProxyConfig(
            name: name,
            type: .shadowsocks,
            server: server,
            port: port,
            shadowsocksConfig: ShadowsocksConfig(
                method: method,
                password: password,
                plugin: plugin,
                pluginOpts: pluginOpts
            ),
            remarks: remarks
        )
    }
    
    static func socks5(
        name: String,
        server: String,
        port: UInt16,
        username: String? = nil,
        password: String? = nil,
        remarks: String? = nil
    ) -> ProxyConfig {
        return ProxyConfig(
            name: name,
            type: .socks5,
            server: server,
            port: port,
            socks5Config: SOCKS5Config(username: username, password: password),
            remarks: remarks
        )
    }
    
    var serverAddress: String {
        return "\(server):\(port)"
    }
}
