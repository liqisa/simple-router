import Foundation

enum RuleType: Codable, Equatable {
    case domain(String)
    case domainSuffix(String)
    case domainKeyword(String)
    case ipCidr(String)
    case geoip(String)
    case appGroup(String)
    case final
    
    var displayName: String {
        switch self {
        case .domain:
            return "域名"
        case .domainSuffix:
            return "域名后缀"
        case .domainKeyword:
            return "域名关键词"
        case .ipCidr:
            return "IP-CIDR"
        case .geoip:
            return "GeoIP"
        case .appGroup:
            return "App分组"
        case .final:
            return "默认规则"
        }
    }
    
    var value: String? {
        switch self {
        case .domain(let value),
             .domainSuffix(let value),
             .domainKeyword(let value),
             .ipCidr(let value),
             .geoip(let value),
             .appGroup(let value):
            return value
        case .final:
            return nil
        }
    }
    
    var typeIdentifier: String {
        switch self {
        case .domain:
            return "DOMAIN"
        case .domainSuffix:
            return "DOMAIN-SUFFIX"
        case .domainKeyword:
            return "DOMAIN-KEYWORD"
        case .ipCidr:
            return "IP-CIDR"
        case .geoip:
            return "GEOIP"
        case .appGroup:
            return "APP-GROUP"
        case .final:
            return "FINAL"
        }
    }
}

enum RuleAction: String, Codable, CaseIterable {
    case proxy = "proxy"
    case direct = "direct"
    case reject = "reject"
    
    var displayName: String {
        switch self {
        case .proxy:
            return "代理"
        case .direct:
            return "直连"
        case .reject:
            return "拒绝"
        }
    }
}

struct Rule: Codable, Identifiable, Equatable {
    var id: UUID
    var type: RuleType
    var action: RuleAction
    var note: String?
    var isEnabled: Bool
    var priority: Int
    var createdAt: Date
    var updatedAt: Date
    
    init(
        id: UUID = UUID(),
        type: RuleType,
        action: RuleAction,
        note: String? = nil,
        isEnabled: Bool = true,
        priority: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.action = action
        self.note = note
        self.isEnabled = isEnabled
        self.priority = priority
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    var ruleDescription: String {
        if let value = type.value {
            return "\(type.typeIdentifier), \(value), \(action.rawValue.uppercased())"
        } else {
            return "\(type.typeIdentifier), \(action.rawValue.uppercased())"
        }
    }
    
    func matches(domain: String) -> Bool {
        switch type {
        case .domain(let pattern):
            return domain.lowercased() == pattern.lowercased()
            
        case .domainSuffix(let suffix):
            let lowerDomain = domain.lowercased()
            let lowerSuffix = suffix.lowercased()
            return lowerDomain == lowerSuffix || lowerDomain.hasSuffix("." + lowerSuffix)
            
        case .domainKeyword(let keyword):
            return domain.lowercased().contains(keyword.lowercased())
            
        case .appGroup, .ipCidr, .geoip, .final:
            return false
        }
    }
    
    func matches(ip: String) -> Bool {
        switch type {
        case .ipCidr(let cidr):
            return isIP(ip, inCIDR: cidr)
        case .geoip:
            return false
        default:
            return false
        }
    }
    
    private func isIP(_ ip: String, inCIDR cidr: String) -> Bool {
        let components = cidr.split(separator: "/")
        guard components.count == 2,
              let prefix = Int(components[1]) else {
            return false
        }
        
        let networkAddress = String(components[0])
        
        guard let ipValue = ipToUInt32(ip),
              let networkValue = ipToUInt32(networkAddress) else {
            return false
        }
        
        let mask = prefix == 0 ? 0 : ~UInt32(0) << (32 - prefix)
        return (ipValue & mask) == (networkValue & mask)
    }
    
    private func ipToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        
        var result: UInt32 = 0
        for part in parts {
            guard let octet = UInt8(part) else { return nil }
            result = result << 8 | UInt32(octet)
        }
        return result
    }
}

struct RuleSet: Codable, Identifiable {
    var id: UUID
    var name: String
    var rules: [Rule]
    var isBuiltIn: Bool
    var createdAt: Date
    var updatedAt: Date
    
    init(
        id: UUID = UUID(),
        name: String,
        rules: [Rule] = [],
        isBuiltIn: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.rules = rules
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
