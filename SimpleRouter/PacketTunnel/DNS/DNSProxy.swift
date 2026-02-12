import Foundation
import Network

protocol DNSProxyDelegate: AnyObject {
    func dnsProxy(_ proxy: DNSProxy, didResolve domain: String, addresses: [String])
    func dnsProxy(_ proxy: DNSProxy, didFailToResolve domain: String, error: Error)
}

final class DNSProxy {
    
    static let shared = DNSProxy()
    
    weak var delegate: DNSProxyDelegate?
    
    private let cache = DNSCache()
    private let domainTracker = DNSDomainTracker()
    private let queue = DispatchQueue(label: "com.simplerouter.dnsproxy", qos: .userInitiated)
    private var upstreamDNSServers: [String] = ["8.8.8.8", "1.1.1.1"]
    private var localDNSPort: UInt16 = 53
    
    private init() {}
    
    func setUpstreamServers(_ servers: [String]) {
        queue.async { [weak self] in
            self?.upstreamDNSServers = servers
        }
    }
    
    func handleDNSPacket(_ packet: Data) -> Data? {
        guard let query = parseDNSQuery(packet) else {
            return nil
        }
        
        domainTracker.recordDomain(query.domain)
        
        if let cachedResponse = cache.get(for: query.domain, type: query.queryType) {
            return buildDNSResponse(
                transactionID: query.transactionID,
                domain: query.domain,
                queryType: query.queryType,
                addresses: cachedResponse.addresses,
                ttl: UInt32(cachedResponse.remainingTTL)
            )
        }
        
        return nil
    }
    
    func resolveAsync(_ packet: Data, completion: @escaping (Data?) -> Void) {
        queue.async { [weak self] in
            guard let self = self,
                  let query = self.parseDNSQuery(packet) else {
                completion(nil)
                return
            }
            
            self.domainTracker.recordDomain(query.domain)
            
            if let cachedResponse = self.cache.get(for: query.domain, type: query.queryType) {
                let response = self.buildDNSResponse(
                    transactionID: query.transactionID,
                    domain: query.domain,
                    queryType: query.queryType,
                    addresses: cachedResponse.addresses,
                    ttl: UInt32(cachedResponse.remainingTTL)
                )
                completion(response)
                return
            }
            
            self.forwardToUpstream(packet, query: query) { [weak self] response in
                if let response = response,
                   let self = self,
                   let parsed = self.parseDNSResponse(response) {
                    self.cache.set(
                        domain: query.domain,
                        type: query.queryType,
                        addresses: parsed.addresses,
                        ttl: parsed.ttl
                    )
                    self.delegate?.dnsProxy(self, didResolve: query.domain, addresses: parsed.addresses)
                }
                completion(response)
            }
        }
    }
    
    func resolve(domain: String, completion: @escaping (Result<[String], Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completion(.failure(DNSProxyError.proxyDeallocated))
                return
            }
            
            self.domainTracker.recordDomain(domain)
            
            if let cachedResponse = self.cache.get(for: domain, type: .a) {
                completion(.success(cachedResponse.addresses))
                return
            }
            
            let query = self.buildDNSQuery(domain: domain, type: .a)
            
            self.forwardToUpstream(query, query: DNSQuery(
                transactionID: UInt16(arc4random_uniform(UInt32(UInt16.max))),
                domain: domain,
                queryType: .a,
                queryClass: .internet
            )) { [weak self] response in
                guard let self = self,
                      let response = response,
                      let parsed = self.parseDNSResponse(response) else {
                    completion(.failure(DNSProxyError.resolutionFailed))
                    return
                }
                
                self.cache.set(domain: domain, type: .a, addresses: parsed.addresses, ttl: parsed.ttl)
                completion(.success(parsed.addresses))
            }
        }
    }
    
    func getTrackedDomains() -> [String] {
        return domainTracker.getAllDomains()
    }
    
    func getRecentDomains(limit: Int) -> [String] {
        return domainTracker.getRecentDomains(limit: limit)
    }
    
    func clearCache() {
        cache.clear()
    }
    
    func clearTrackedDomains() {
        domainTracker.clear()
    }
}

extension DNSProxy {
    
    private func parseDNSQuery(_ data: Data) -> DNSQuery? {
        guard data.count >= 12 else { return nil }
        
        let bytes = [UInt8](data)
        
        let transactionID = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
        
        let flags = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
        let isQuery = (flags & 0x8000) == 0
        guard isQuery else { return nil }
        
        let questionCount = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
        guard questionCount >= 1 else { return nil }
        
        var offset = 12
        guard let (domain, newOffset) = parseDomainName(bytes, offset: offset) else {
            return nil
        }
        offset = newOffset
        
        guard offset + 4 <= bytes.count else { return nil }
        
        let queryType = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
        let queryClass = UInt16(bytes[offset + 2]) << 8 | UInt16(bytes[offset + 3])
        
        return DNSQuery(
            transactionID: transactionID,
            domain: domain,
            queryType: DNSRecordType(rawValue: queryType) ?? .a,
            queryClass: DNSClass(rawValue: queryClass) ?? .internet
        )
    }
    
    private func parseDomainName(_ bytes: [UInt8], offset: Int) -> (String, Int)? {
        var labels: [String] = []
        var currentOffset = offset
        var jumped = false
        var jumpOffset = 0
        
        while currentOffset < bytes.count {
            let length = Int(bytes[currentOffset])
            
            if length == 0 {
                if !jumped {
                    currentOffset += 1
                }
                break
            }
            
            if (length & 0xC0) == 0xC0 {
                if currentOffset + 1 >= bytes.count { return nil }
                let pointer = Int(bytes[currentOffset] & 0x3F) << 8 | Int(bytes[currentOffset + 1])
                if !jumped {
                    jumpOffset = currentOffset + 2
                    jumped = true
                }
                currentOffset = pointer
                continue
            }
            
            currentOffset += 1
            guard currentOffset + length <= bytes.count else { return nil }
            
            let label = bytes[currentOffset..<currentOffset + length]
            if let labelString = String(bytes: label, encoding: .utf8) {
                labels.append(labelString)
            }
            currentOffset += length
        }
        
        let finalOffset = jumped ? jumpOffset : currentOffset
        return (labels.joined(separator: "."), finalOffset)
    }
    
    private func parseDNSResponse(_ data: Data) -> DNSResponse? {
        guard data.count >= 12 else { return nil }
        
        let bytes = [UInt8](data)
        
        let flags = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
        let isResponse = (flags & 0x8000) != 0
        guard isResponse else { return nil }
        
        let answerCount = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        guard answerCount >= 1 else { return nil }
        
        var offset = 12
        
        let questionCount = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
        for _ in 0..<questionCount {
            guard let (_, newOffset) = parseDomainName(bytes, offset: offset) else {
                return nil
            }
            offset = newOffset + 4
        }
        
        var addresses: [String] = []
        var ttl: UInt32 = 0
        
        for _ in 0..<answerCount {
            guard let (_, newOffset) = parseDomainName(bytes, offset: offset) else {
                break
            }
            offset = newOffset
            
            guard offset + 10 <= bytes.count else { break }
            
            let recordType = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
            offset += 4
            
            let recordTTL = UInt32(bytes[offset]) << 24 |
                           UInt32(bytes[offset + 1]) << 16 |
                           UInt32(bytes[offset + 2]) << 8 |
                           UInt32(bytes[offset + 3])
            if ttl == 0 || recordTTL < ttl {
                ttl = recordTTL
            }
            offset += 4
            
            let dataLength = Int(UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1]))
            offset += 2
            
            guard offset + dataLength <= bytes.count else { break }
            
            if recordType == DNSRecordType.a.rawValue && dataLength == 4 {
                let ip = "\(bytes[offset]).\(bytes[offset + 1]).\(bytes[offset + 2]).\(bytes[offset + 3])"
                addresses.append(ip)
            } else if recordType == DNSRecordType.aaaa.rawValue && dataLength == 16 {
                var parts: [String] = []
                for i in stride(from: offset, to: offset + 16, by: 2) {
                    let part = UInt16(bytes[i]) << 8 | UInt16(bytes[i + 1])
                    parts.append(String(format: "%x", part))
                }
                addresses.append(parts.joined(separator: ":"))
            }
            
            offset += dataLength
        }
        
        return DNSResponse(addresses: addresses, ttl: ttl)
    }
}

extension DNSProxy {
    
    private func buildDNSQuery(domain: String, type: DNSRecordType) -> Data {
        var data = Data()
        
        let transactionID = UInt16(arc4random_uniform(UInt32(UInt16.max)))
        data.append(UInt8(transactionID >> 8))
        data.append(UInt8(transactionID & 0xFF))
        
        data.append(0x01)
        data.append(0x00)
        
        data.append(0x00)
        data.append(0x01)
        
        data.append(0x00)
        data.append(0x00)
        
        data.append(0x00)
        data.append(0x00)
        
        data.append(0x00)
        data.append(0x00)
        
        let labels = domain.split(separator: ".")
        for label in labels {
            data.append(UInt8(label.count))
            data.append(contentsOf: label.utf8)
        }
        data.append(0x00)
        
        data.append(UInt8(type.rawValue >> 8))
        data.append(UInt8(type.rawValue & 0xFF))
        
        data.append(0x00)
        data.append(0x01)
        
        return data
    }
    
    private func buildDNSResponse(
        transactionID: UInt16,
        domain: String,
        queryType: DNSRecordType,
        addresses: [String],
        ttl: UInt32
    ) -> Data {
        var data = Data()
        
        data.append(UInt8(transactionID >> 8))
        data.append(UInt8(transactionID & 0xFF))
        
        data.append(0x81)
        data.append(0x80)
        
        data.append(0x00)
        data.append(0x01)
        
        data.append(UInt8(addresses.count >> 8))
        data.append(UInt8(addresses.count & 0xFF))
        
        data.append(0x00)
        data.append(0x00)
        
        data.append(0x00)
        data.append(0x00)
        
        let labels = domain.split(separator: ".")
        for label in labels {
            data.append(UInt8(label.count))
            data.append(contentsOf: label.utf8)
        }
        data.append(0x00)
        
        data.append(UInt8(queryType.rawValue >> 8))
        data.append(UInt8(queryType.rawValue & 0xFF))
        
        data.append(0x00)
        data.append(0x01)
        
        for address in addresses {
            data.append(0xC0)
            data.append(0x0C)
            
            if queryType == .a {
                data.append(0x00)
                data.append(0x01)
            } else if queryType == .aaaa {
                data.append(0x00)
                data.append(0x1C)
            } else {
                data.append(UInt8(queryType.rawValue >> 8))
                data.append(UInt8(queryType.rawValue & 0xFF))
            }
            
            data.append(0x00)
            data.append(0x01)
            
            data.append(UInt8((ttl >> 24) & 0xFF))
            data.append(UInt8((ttl >> 16) & 0xFF))
            data.append(UInt8((ttl >> 8) & 0xFF))
            data.append(UInt8(ttl & 0xFF))
            
            if queryType == .a {
                let parts = address.split(separator: ".")
                data.append(0x00)
                data.append(0x04)
                for part in parts {
                    if let byte = UInt8(part) {
                        data.append(byte)
                    }
                }
            } else if queryType == .aaaa {
                data.append(0x00)
                data.append(0x10)
                let parts = address.split(separator: ":")
                for part in parts {
                    if let value = UInt16(part, radix: 16) {
                        data.append(UInt8(value >> 8))
                        data.append(UInt8(value & 0xFF))
                    }
                }
            }
        }
        
        return data
    }
    
    func buildNXDomainResponse(transactionID: UInt16, domain: String, queryType: DNSRecordType) -> Data {
        var data = Data()
        
        data.append(UInt8(transactionID >> 8))
        data.append(UInt8(transactionID & 0xFF))
        
        data.append(0x81)
        data.append(0x83)
        
        data.append(0x00)
        data.append(0x01)
        
        data.append(0x00)
        data.append(0x00)
        
        data.append(0x00)
        data.append(0x00)
        
        data.append(0x00)
        data.append(0x00)
        
        let labels = domain.split(separator: ".")
        for label in labels {
            data.append(UInt8(label.count))
            data.append(contentsOf: label.utf8)
        }
        data.append(0x00)
        
        data.append(UInt8(queryType.rawValue >> 8))
        data.append(UInt8(queryType.rawValue & 0xFF))
        
        data.append(0x00)
        data.append(0x01)
        
        return data
    }
}

extension DNSProxy {
    
    private func forwardToUpstream(_ data: Data, query: DNSQuery, completion: @escaping (Data?) -> Void) {
        guard let serverAddress = upstreamDNSServers.first else {
            completion(nil)
            return
        }
        
        let udpQueue = DispatchQueue(label: "com.simplerouter.dns.udp")
        
        guard let host = NWEndpoint.Host(serverAddress),
              let connection = try? NWConnection(
                host: host,
                port: NWEndpoint.Port(integerLiteral: 53),
                using: .udp
              ) else {
            completion(nil)
            return
        }
        
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: data, completion: .contentProcessed { error in
                    if error != nil {
                        completion(nil)
                        connection.cancel()
                        return
                    }
                    
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 65535) { content, _, _, error in
                        if error != nil {
                            completion(nil)
                        } else {
                            completion(content)
                        }
                        connection.cancel()
                    }
                })
            case .failed, .cancelled:
                completion(nil)
            default:
                break
            }
        }
        
        connection.start(queue: udpQueue)
        
        udpQueue.asyncAfter(deadline: .now() + Constants.Network.defaultTimeout) {
            if connection.state != .cancelled {
                connection.cancel()
                completion(nil)
            }
        }
    }
}

final class DNSCache {
    
    private var cache: [String: DNSCacheEntry] = [:]
    private let lock = NSLock()
    private let maxEntries = 1000
    
    func get(for domain: String, type: DNSRecordType) -> DNSCacheEntry? {
        lock.lock()
        defer { lock.unlock() }
        
        let key = "\(domain)_\(type.rawValue)"
        guard let entry = cache[key] else { return nil }
        
        if entry.isExpired {
            cache.removeValue(forKey: key)
            return nil
        }
        
        return entry
    }
    
    func set(domain: String, type: DNSRecordType, addresses: [String], ttl: UInt32) {
        lock.lock()
        defer { lock.unlock() }
        
        if cache.count >= maxEntries {
            evictExpiredEntries()
        }
        
        let key = "\(domain)_\(type.rawValue)"
        cache[key] = DNSCacheEntry(
            addresses: addresses,
            ttl: ttl,
            createdAt: Date()
        )
    }
    
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
    }
    
    private func evictExpiredEntries() {
        cache = cache.filter { !$0.value.isExpired }
        
        if cache.count >= maxEntries {
            let sortedKeys = cache.sorted { $0.value.createdAt < $1.value.createdAt }
            let keysToRemove = sortedKeys.prefix(maxEntries / 4).map { $0.key }
            keysToRemove.forEach { cache.removeValue(forKey: $0) }
        }
    }
}

struct DNSCacheEntry {
    let addresses: [String]
    let ttl: UInt32
    let createdAt: Date
    
    var isExpired: Bool {
        return Date().timeIntervalSince(createdAt) > TimeInterval(ttl)
    }
    
    var remainingTTL: Int {
        let elapsed = Date().timeIntervalSince(createdAt)
        let remaining = TimeInterval(ttl) - elapsed
        return max(0, Int(remaining))
    }
}

final class DNSDomainTracker {
    
    private var domains: [String: DomainRecord] = [:]
    private let lock = NSLock()
    private let maxDomains = 10000
    
    func recordDomain(_ domain: String) {
        lock.lock()
        defer { lock.unlock() }
        
        let normalizedDomain = domain.lowercased()
        
        if var record = domains[normalizedDomain] {
            record.queryCount += 1
            record.lastQueryTime = Date()
            domains[normalizedDomain] = record
        } else {
            if domains.count >= maxDomains {
                evictOldestEntries()
            }
            domains[normalizedDomain] = DomainRecord(
                domain: normalizedDomain,
                firstQueryTime: Date(),
                lastQueryTime: Date(),
                queryCount: 1
            )
        }
    }
    
    func getAllDomains() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(domains.keys)
    }
    
    func getRecentDomains(limit: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        
        return domains.values
            .sorted { $0.lastQueryTime > $1.lastQueryTime }
            .prefix(limit)
            .map { $0.domain }
    }
    
    func getDomainRecord(_ domain: String) -> DomainRecord? {
        lock.lock()
        defer { lock.unlock() }
        return domains[domain.lowercased()]
    }
    
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        domains.removeAll()
    }
    
    private func evictOldestEntries() {
        let sortedDomains = domains.sorted { $0.value.lastQueryTime < $1.value.lastQueryTime }
        let keysToRemove = sortedDomains.prefix(maxDomains / 4).map { $0.key }
        keysToRemove.forEach { domains.removeValue(forKey: $0) }
    }
}

struct DomainRecord {
    let domain: String
    let firstQueryTime: Date
    var lastQueryTime: Date
    var queryCount: Int
}

struct DNSQuery {
    let transactionID: UInt16
    let domain: String
    let queryType: DNSRecordType
    let queryClass: DNSClass
}

struct DNSResponse {
    let addresses: [String]
    let ttl: UInt32
}

enum DNSRecordType: UInt16 {
    case a = 1
    case ns = 2
    case cname = 5
    case soa = 6
    case ptr = 12
    case mx = 15
    case txt = 16
    case aaaa = 28
    case srv = 33
    case any = 255
}

enum DNSClass: UInt16 {
    case internet = 1
    case chaos = 3
    case hesiod = 4
    case any = 255
}

enum DNSProxyError: LocalizedError {
    case invalidPacket
    case resolutionFailed
    case timeout
    case proxyDeallocated
    case noUpstreamServer
    
    var errorDescription: String? {
        switch self {
        case .invalidPacket:
            return "Invalid DNS packet format"
        case .resolutionFailed:
            return "DNS resolution failed"
        case .timeout:
            return "DNS resolution timeout"
        case .proxyDeallocated:
            return "DNS proxy was deallocated"
        case .noUpstreamServer:
            return "No upstream DNS server available"
        }
    }
}
