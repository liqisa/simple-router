import Foundation

protocol RuleEngineDelegate: AnyObject {
    func ruleEngine(_ engine: RuleEngine, didMatchRule rule: Rule, for target: String)
}

final class RuleEngine {
    
    static let shared = RuleEngine()
    
    weak var delegate: RuleEngineDelegate?
    
    private var rules: [Rule] = []
    private var appMappings: [AppDomainMapping] = []
    private var geoIPDatabase: GeoIPDatabase?
    private let queue = DispatchQueue(label: "com.simplerouter.ruleengine", qos: .userInitiated)
    private let lock = NSLock()
    
    private init() {
        loadConfiguration()
    }
    
    func loadConfiguration() {
        queue.async { [weak self] in
            self?.loadRules()
            self?.loadAppMappings()
            self?.loadGeoIPDatabase()
        }
    }
    
    private func loadRules() {
        do {
            let loadedRules = try ConfigStorage.shared.loadRules()
            lock.lock()
            rules = loadedRules.filter { $0.isEnabled }.sorted { $0.priority > $1.priority }
            lock.unlock()
        } catch {
            lock.lock()
            rules = []
            lock.unlock()
        }
    }
    
    private func loadAppMappings() {
        do {
            let loadedMappings = try ConfigStorage.shared.loadAppMappings()
            lock.lock()
            appMappings = loadedMappings.filter { $0.isEnabled }
            if appMappings.isEmpty {
                appMappings = AppMappingPresets.all.filter { $0.isEnabled }
            }
            lock.unlock()
        } catch {
            lock.lock()
            appMappings = AppMappingPresets.all.filter { $0.isEnabled }
            lock.unlock()
        }
    }
    
    private func loadGeoIPDatabase() {
        geoIPDatabase = GeoIPDatabase.load()
    }
    
    func reloadConfiguration() {
        loadConfiguration()
    }
    
    func match(domain: String) -> RuleAction {
        lock.lock()
        let currentRules = rules
        let currentAppMappings = appMappings
        lock.unlock()
        
        for rule in currentRules {
            if matchRule(rule, domain: domain, ip: nil, appMappings: currentAppMappings) {
                delegate?.ruleEngine(self, didMatchRule: rule, for: domain)
                return rule.action
            }
        }
        
        if !isKnownDomain(domain, in: currentAppMappings) {
            UnmatchedDomainTracker.shared.recordUnmatchedDomain(domain)
        }
        
        return findFinalRule(in: currentRules)?.action ?? .direct
    }
    
    func match(ip: String) -> RuleAction {
        lock.lock()
        let currentRules = rules
        let currentAppMappings = appMappings
        lock.unlock()
        
        for rule in currentRules {
            if matchRule(rule, domain: nil, ip: ip, appMappings: currentAppMappings) {
                delegate?.ruleEngine(self, didMatchRule: rule, for: ip)
                return rule.action
            }
        }
        
        return findFinalRule(in: currentRules)?.action ?? .direct
    }
    
    func match(domain: String?, ip: String?) -> RuleAction {
        lock.lock()
        let currentRules = rules
        let currentAppMappings = appMappings
        lock.unlock()
        
        for rule in currentRules {
            if matchRule(rule, domain: domain, ip: ip, appMappings: currentAppMappings) {
                let target = domain ?? ip ?? "unknown"
                delegate?.ruleEngine(self, didMatchRule: rule, for: target)
                return rule.action
            }
        }
        
        if let domain = domain, !isKnownDomain(domain, in: currentAppMappings) {
            UnmatchedDomainTracker.shared.recordUnmatchedDomain(domain)
        }
        
        return findFinalRule(in: currentRules)?.action ?? .direct
    }
    
    func matchWithRule(domain: String?, ip: String?) -> (action: RuleAction, rule: Rule?) {
        lock.lock()
        let currentRules = rules
        let currentAppMappings = appMappings
        lock.unlock()
        
        for rule in currentRules {
            if matchRule(rule, domain: domain, ip: ip, appMappings: currentAppMappings) {
                let target = domain ?? ip ?? "unknown"
                delegate?.ruleEngine(self, didMatchRule: rule, for: target)
                return (rule.action, rule)
            }
        }
        
        let finalRule = findFinalRule(in: currentRules)
        return (finalRule?.action ?? .direct, finalRule)
    }
    
    private func matchRule(_ rule: Rule, domain: String?, ip: String?, appMappings: [AppDomainMapping]) -> Bool {
        switch rule.type {
        case .domain(let pattern):
            return matchDomain(domain, pattern: pattern)
            
        case .domainSuffix(let suffix):
            return matchDomainSuffix(domain, suffix: suffix)
            
        case .domainKeyword(let keyword):
            return matchDomainKeyword(domain, keyword: keyword)
            
        case .ipCidr(let cidr):
            return matchIPCIDR(ip, cidr: cidr)
            
        case .geoip(let countryCode):
            return matchGeoIP(ip, countryCode: countryCode)
            
        case .appGroup(let appName):
            return matchAppGroup(domain, appName: appName, appMappings: appMappings)
            
        case .final:
            return false
        }
    }
    
    private func matchDomain(_ domain: String?, pattern: String) -> Bool {
        guard let domain = domain else { return false }
        return domain.lowercased() == pattern.lowercased()
    }
    
    private func matchDomainSuffix(_ domain: String?, suffix: String) -> Bool {
        guard let domain = domain else { return false }
        let lowerDomain = domain.lowercased()
        let lowerSuffix = suffix.lowercased()
        return lowerDomain == lowerSuffix || lowerDomain.hasSuffix("." + lowerSuffix)
    }
    
    private func matchDomainKeyword(_ domain: String?, keyword: String) -> Bool {
        guard let domain = domain else { return false }
        return domain.lowercased().contains(keyword.lowercased())
    }
    
    private func matchIPCIDR(_ ip: String?, cidr: String) -> Bool {
        guard let ip = ip else { return false }
        
        let isIPv6 = ip.contains(":")
        let cidrIsIPv6 = cidr.contains(":")
        
        if isIPv6 != cidrIsIPv6 {
            return false
        }
        
        if isIPv6 {
            return matchIPv6CIDR(ip, cidr: cidr)
        } else {
            return matchIPv4CIDR(ip, cidr: cidr)
        }
    }
    
    private func matchIPv4CIDR(_ ip: String, cidr: String) -> Bool {
        let components = cidr.split(separator: "/")
        guard components.count == 2,
              let prefix = Int(components[1]),
              prefix >= 0 && prefix <= 32 else {
            return false
        }
        
        let networkAddress = String(components[0])
        
        guard let ipValue = ipv4ToUInt32(ip),
              let networkValue = ipv4ToUInt32(networkAddress) else {
            return false
        }
        
        let mask: UInt32 = prefix == 0 ? 0 : ~UInt32(0) << (32 - prefix)
        return (ipValue & mask) == (networkValue & mask)
    }
    
    private func matchIPv6CIDR(_ ip: String, cidr: String) -> Bool {
        let components = cidr.split(separator: "/")
        guard components.count == 2,
              let prefix = Int(components[1]),
              prefix >= 0 && prefix <= 128 else {
            return false
        }
        
        let networkAddress = String(components[0])
        
        guard let ipBytes = ipv6ToBytes(ip),
              let networkBytes = ipv6ToBytes(networkAddress) else {
            return false
        }
        
        var remainingBits = prefix
        for i in 0..<16 {
            if remainingBits >= 8 {
                if ipBytes[i] != networkBytes[i] {
                    return false
                }
                remainingBits -= 8
            } else if remainingBits > 0 {
                let mask = UInt8(0xFF) << (8 - remainingBits)
                if (ipBytes[i] & mask) != (networkBytes[i] & mask) {
                    return false
                }
                remainingBits = 0
            }
        }
        
        return true
    }
    
    private func ipv4ToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        
        var result: UInt32 = 0
        for part in parts {
            guard let octet = UInt8(part) else { return nil }
            result = result << 8 | UInt32(octet)
        }
        return result
    }
    
    private func ipv6ToBytes(_ ip: String) -> [UInt8]? {
        var address = ip
        
        if let percentIndex = address.firstIndex(of: "%") {
            address = String(address[..<percentIndex])
        }
        
        var groups: [String] = []
        var doubleColonIndex: Int? = nil
        
        if address.hasPrefix("::") {
            doubleColonIndex = 0
            address = String(address.dropFirst(2))
        } else if address.hasSuffix("::") {
            doubleColonIndex = address.split(separator: ":").count
            address = String(address.dropLast(2))
        } else if address.contains("::") {
            let parts = address.components(separatedBy: "::")
            guard parts.count == 2 else { return nil }
            groups = parts[0].split(separator: ":").map { String($0) }
            doubleColonIndex = groups.count
            let rightGroups = parts[1].split(separator: ":").map { String($0) }
            let zerosNeeded = 8 - groups.count - rightGroups.count
            groups += Array(repeating: "0", count: zerosNeeded)
            groups += rightGroups
        }
        
        if groups.isEmpty {
            groups = address.split(separator: ":").map { String($0) }
            if let idx = doubleColonIndex {
                let zerosNeeded = 8 - groups.count
                var newGroups: [String] = []
                for (i, group) in groups.enumerated() {
                    if i == idx {
                        newGroups += Array(repeating: "0", count: zerosNeeded)
                    }
                    newGroups.append(group)
                }
                if idx == groups.count {
                    newGroups += Array(repeating: "0", count: zerosNeeded)
                }
                groups = newGroups
            }
        }
        
        guard groups.count == 8 else { return nil }
        
        var bytes: [UInt8] = []
        for group in groups {
            guard let value = UInt16(group, radix: 16) else { return nil }
            bytes.append(UInt8(value >> 8))
            bytes.append(UInt8(value & 0xFF))
        }
        
        return bytes
    }
    
    private func matchGeoIP(_ ip: String?, countryCode: String) -> Bool {
        guard let ip = ip,
              let database = geoIPDatabase else {
            return false
        }
        
        if let country = database.lookup(ip: ip) {
            return country.uppercased() == countryCode.uppercased()
        }
        
        return false
    }
    
    private func matchAppGroup(_ domain: String?, appName: String, appMappings: [AppDomainMapping]) -> Bool {
        guard let domain = domain else { return false }
        
        let lowerAppName = appName.lowercased()
        
        for mapping in appMappings {
            if mapping.appName.lowercased() == lowerAppName ||
               mapping.bundleId.lowercased().contains(lowerAppName) {
                if mapping.matchesDomain(domain) {
                    return true
                }
            }
        }
        
        return false
    }
    
    private func isKnownDomain(_ domain: String, in appMappings: [AppDomainMapping]) -> Bool {
        for mapping in appMappings {
            if mapping.matchesDomain(domain) {
                return true
            }
        }
        return false
    }
    
    private func findFinalRule(in rules: [Rule]) -> Rule? {
        return rules.first { rule in
            if case .final = rule.type {
                return true
            }
            return false
        }
    }
    
    func setRules(_ newRules: [Rule]) {
        lock.lock()
        rules = newRules.filter { $0.isEnabled }.sorted { $0.priority > $1.priority }
        lock.unlock()
    }
    
    func setAppMappings(_ newMappings: [AppDomainMapping]) {
        lock.lock()
        appMappings = newMappings.filter { $0.isEnabled }
        lock.unlock()
    }
    
    func getRules() -> [Rule] {
        lock.lock()
        defer { lock.unlock() }
        return rules
    }
    
    func getAppMappings() -> [AppDomainMapping] {
        lock.lock()
        defer { lock.unlock() }
        return appMappings
    }
}

final class GeoIPDatabase {
    
    private var ipv4Ranges: [(range: ClosedRange<UInt32>, countryCode: String)] = []
    private var ipv6Ranges: [(startBytes: [UInt8], endBytes: [UInt8], countryCode: String)] = []
    
    static func load() -> GeoIPDatabase? {
        let database = GeoIPDatabase()
        
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.simplerouter.shared"
        ) else {
            return database
        }
        
        let geoipFileURL = containerURL.appendingPathComponent("GeoIP.dat")
        
        guard FileManager.default.fileExists(atPath: geoipFileURL.path) else {
            return database
        }
        
        do {
            let data = try Data(contentsOf: geoipFileURL)
            database.parseGeoIPData(data)
            return database
        } catch {
            return database
        }
    }
    
    private func parseGeoIPData(_ data: Data) {
        guard data.count >= 4 else { return }
        
        var offset = 0
        
        let headerMagic = data.subdata(in: 0..<4)
        if headerMagic == Data([0x47, 0x45, 0x4F, 0x49]) {
            offset = 4
            parseCustomFormat(data, offset: &offset)
        } else {
            parseCSVFormat(data)
        }
    }
    
    private func parseCustomFormat(_ data: Data, offset: inout Int) {
        guard offset + 4 <= data.count else { return }
        
        let ipv4Count = Int(data[offset]) << 24 | Int(data[offset + 1]) << 16 |
                        Int(data[offset + 2]) << 8 | Int(data[offset + 3])
        offset += 4
        
        for _ in 0..<ipv4Count {
            guard offset + 10 <= data.count else { break }
            
            let startIP = UInt32(data[offset]) << 24 | UInt32(data[offset + 1]) << 16 |
                         UInt32(data[offset + 2]) << 8 | UInt32(data[offset + 3])
            offset += 4
            
            let endIP = UInt32(data[offset]) << 24 | UInt32(data[offset + 1]) << 16 |
                       UInt32(data[offset + 2]) << 8 | UInt32(data[offset + 3])
            offset += 4
            
            let countryCode = String(bytes: data.subdata(in: offset..<(offset + 2)), encoding: .ascii) ?? "??"
            offset += 2
            
            ipv4Ranges.append((range: startIP...endIP, countryCode: countryCode))
        }
        
        ipv4Ranges.sort { $0.range.lowerBound < $1.range.lowerBound }
    }
    
    private func parseCSVFormat(_ data: Data) {
        guard let content = String(data: data, encoding: .utf8) else { return }
        
        let lines = content.components(separatedBy: .newlines)
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }
            
            let fields = trimmed.components(separatedBy: ",")
            guard fields.count >= 3 else { continue }
            
            let startIP = fields[0].trimmingCharacters(in: .whitespaces)
            let endIP = fields[1].trimmingCharacters(in: .whitespaces)
            let countryCode = fields[2].trimmingCharacters(in: .whitespaces)
            
            if startIP.contains(":") {
                if let startBytes = ipv6ToBytes(startIP),
                   let endBytes = ipv6ToBytes(endIP) {
                    ipv6Ranges.append((startBytes: startBytes, endBytes: endBytes, countryCode: countryCode))
                }
            } else {
                if let start = ipv4ToUInt32(startIP),
                   let end = ipv4ToUInt32(endIP) {
                    ipv4Ranges.append((range: start...end, countryCode: countryCode))
                }
            }
        }
        
        ipv4Ranges.sort { $0.range.lowerBound < $1.range.lowerBound }
    }
    
    func lookup(ip: String) -> String? {
        if ip.contains(":") {
            return lookupIPv6(ip)
        } else {
            return lookupIPv4(ip)
        }
    }
    
    private func lookupIPv4(_ ip: String) -> String? {
        guard let ipValue = ipv4ToUInt32(ip) else { return nil }
        
        var left = 0
        var right = ipv4Ranges.count - 1
        
        while left <= right {
            let mid = (left + right) / 2
            let range = ipv4Ranges[mid].range
            
            if range.contains(ipValue) {
                return ipv4Ranges[mid].countryCode
            } else if ipValue < range.lowerBound {
                right = mid - 1
            } else {
                left = mid + 1
            }
        }
        
        return nil
    }
    
    private func lookupIPv6(_ ip: String) -> String? {
        guard let ipBytes = ipv6ToBytes(ip) else { return nil }
        
        for entry in ipv6Ranges {
            if compareBytes(ipBytes, entry.startBytes) >= 0 &&
               compareBytes(ipBytes, entry.endBytes) <= 0 {
                return entry.countryCode
            }
        }
        
        return nil
    }
    
    private func compareBytes(_ a: [UInt8], _ b: [UInt8]) -> Int {
        for i in 0..<min(a.count, b.count) {
            if a[i] < b[i] { return -1 }
            if a[i] > b[i] { return 1 }
        }
        return 0
    }
    
    private func ipv4ToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        
        var result: UInt32 = 0
        for part in parts {
            guard let octet = UInt8(part) else { return nil }
            result = result << 8 | UInt32(octet)
        }
        return result
    }
    
    private func ipv6ToBytes(_ ip: String) -> [UInt8]? {
        var address = ip
        
        if let percentIndex = address.firstIndex(of: "%") {
            address = String(address[..<percentIndex])
        }
        
        var groups: [String] = []
        
        if address.contains("::") {
            let parts = address.components(separatedBy: "::")
            guard parts.count <= 2 else { return nil }
            
            let leftGroups = parts[0].isEmpty ? [] : parts[0].split(separator: ":").map { String($0) }
            let rightGroups = parts.count > 1 && !parts[1].isEmpty ? parts[1].split(separator: ":").map { String($0) } : []
            
            let zerosNeeded = 8 - leftGroups.count - rightGroups.count
            guard zerosNeeded >= 0 else { return nil }
            
            groups = leftGroups + Array(repeating: "0", count: zerosNeeded) + rightGroups
        } else {
            groups = address.split(separator: ":").map { String($0) }
        }
        
        guard groups.count == 8 else { return nil }
        
        var bytes: [UInt8] = []
        for group in groups {
            guard let value = UInt16(group, radix: 16) else { return nil }
            bytes.append(UInt8(value >> 8))
            bytes.append(UInt8(value & 0xFF))
        }
        
        return bytes
    }
}
