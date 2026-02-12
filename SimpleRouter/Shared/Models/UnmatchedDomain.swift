import Foundation

struct UnmatchedDomainRecord: Codable, Identifiable {
    var id: UUID
    let domain: String
    var firstSeenAt: Date
    var lastSeenAt: Date
    var requestCount: Int
    var totalBytes: Int64
    var suggestedApp: String?
    var userAssignedApp: String?
    var isIgnored: Bool
    
    init(
        id: UUID = UUID(),
        domain: String,
        firstSeenAt: Date = Date(),
        lastSeenAt: Date = Date(),
        requestCount: Int = 1,
        totalBytes: Int64 = 0,
        suggestedApp: String? = nil,
        userAssignedApp: String? = nil,
        isIgnored: Bool = false
    ) {
        self.id = id
        self.domain = domain
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
        self.requestCount = requestCount
        self.totalBytes = totalBytes
        self.suggestedApp = suggestedApp
        self.userAssignedApp = userAssignedApp
        self.isIgnored = isIgnored
    }
}

struct DomainAnalysisResult {
    let domain: String
    let possibleApps: [AppSuggestion]
    let domainPattern: DomainPattern
}

struct AppSuggestion {
    let appName: String
    let confidence: Double
    let reason: String
}

enum DomainPattern {
    case cdn
    case api
    case tracking
    case ads
    case media
    case unknown
    
    var displayName: String {
        switch self {
        case .cdn: return "CDN"
        case .api: return "API"
        case .tracking: return "追踪"
        case .ads: return "广告"
        case .media: return "媒体"
        case .unknown: return "未知"
        }
    }
}

class UnmatchedDomainTracker {
    static let shared = UnmatchedDomainTracker()
    
    private var records: [String: UnmatchedDomainRecord] = [:]
    private let lock = NSLock()
    private let storageKey = "unmatched_domains"
    
    private init() {
        loadFromStorage()
    }
    
    func recordUnmatchedDomain(_ domain: String, bytes: Int64 = 0) {
        lock.lock()
        defer { lock.unlock() }
        
        let normalizedDomain = normalizeDomain(domain)
        
        if var existing = records[normalizedDomain] {
            existing.lastSeenAt = Date()
            existing.requestCount += 1
            existing.totalBytes += bytes
            records[normalizedDomain] = existing
        } else {
            let record = UnmatchedDomainRecord(
                domain: normalizedDomain,
                totalBytes: bytes,
                suggestedApp: analyzeDomain(normalizedDomain)?.possibleApps.first?.appName
            )
            records[normalizedDomain] = record
        }
        
        saveToStorage()
    }
    
    func getAllUnmatchedDomains() -> [UnmatchedDomainRecord] {
        lock.lock()
        defer { lock.unlock() }
        return Array(records.values).sorted { $0.requestCount > $1.requestCount }
    }
    
    func getTopUnmatchedDomains(limit: Int = 50) -> [UnmatchedDomainRecord] {
        return Array(getAllUnmatchedDomains().prefix(limit))
    }
    
    func getUnignoredDomains() -> [UnmatchedDomainRecord] {
        return getAllUnmatchedDomains().filter { !$0.isIgnored }
    }
    
    func ignoreDomain(_ domain: String) {
        lock.lock()
        defer { lock.unlock() }
        
        if var record = records[domain] {
            record.isIgnored = true
            records[domain] = record
            saveToStorage()
        }
    }
    
    func assignToApp(_ domain: String, appName: String) {
        lock.lock()
        defer { lock.unlock() }
        
        if var record = records[domain] {
            record.userAssignedApp = appName
            records[domain] = record
            saveToStorage()
        }
    }
    
    func removeDomain(_ domain: String) {
        lock.lock()
        defer { lock.unlock() }
        
        records.removeValue(forKey: domain)
        saveToStorage()
    }
    
    func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        
        records.removeAll()
        saveToStorage()
    }
    
    func analyzeDomain(_ domain: String) -> DomainAnalysisResult? {
        let analyzer = DomainAnalyzer()
        return analyzer.analyze(domain)
    }
    
    func batchAnalyze() -> [DomainAnalysisResult] {
        let analyzer = DomainAnalyzer()
        return getAllUnmatchedDomains()
            .filter { !$0.isIgnored }
            .compactMap { analyzer.analyze($0.domain) }
    }
    
    func generateSuggestedMappings() -> [AppDomainMapping] {
        var appDomains: [String: [String]] = [:]
        
        for record in getAllUnmatchedDomains() {
            guard !record.isIgnored else { continue }
            
            let appName = record.userAssignedApp ?? record.suggestedApp
            guard let app = appName else { continue }
            
            let pattern = extractWildcardPattern(from: record.domain)
            if appDomains[app] == nil {
                appDomains[app] = []
            }
            if !appDomains[app]!.contains(pattern) {
                appDomains[app]!.append(pattern)
            }
        }
        
        return appDomains.map { (appName, domains) in
            AppDomainMapping(
                appName: appName,
                bundleId: "",
                domains: domains,
                category: .other,
                isBuiltIn: false
            )
        }
    }
    
    private func normalizeDomain(_ domain: String) -> String {
        return domain.lowercased().trimmingCharacters(in: .whitespaces)
    }
    
    private func extractWildcardPattern(from domain: String) -> String {
        let parts = domain.split(separator: ".")
        if parts.count >= 2 {
            let mainDomain = parts.suffix(2).joined(separator: ".")
            return "*." + mainDomain
        }
        return domain
    }
    
    private func loadFromStorage() {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Constants.AppGroup.identifier
        ) else { return }
        
        let fileURL = containerURL.appendingPathComponent("unmatched_domains.json")
        
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        
        do {
            let data = try Data(contentsOf: fileURL)
            let loadedRecords = try JSONDecoder().decode([UnmatchedDomainRecord].self, from: data)
            records = Dictionary(uniqueKeysWithValues: loadedRecords.map { ($0.domain, $0) })
        } catch {
            Logger.shared.error("Failed to load unmatched domains: \(error)")
        }
    }
    
    private func saveToStorage() {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Constants.AppGroup.identifier
        ) else { return }
        
        let fileURL = containerURL.appendingPathComponent("unmatched_domains.json")
        
        do {
            let data = try JSONEncoder().encode(Array(records.values))
            try data.write(to: fileURL)
        } catch {
            Logger.shared.error("Failed to save unmatched domains: \(error)")
        }
    }
}

class DomainAnalyzer {
    
    private let cdnPatterns = [
        "cdn", "static", "assets", "img", "images", "media", "video",
        "download", "dl", "cache", "edge", "fastly", "cloudfront",
        "akamai", "cloudflare", "qcloud", "alicdn", "bytecdn"
    ]
    
    private let apiPatterns = [
        "api", "gateway", "service", "rpc", "grpc", "rest", "graphql",
        "backend", "server", "ws", "websocket"
    ]
    
    private let trackingPatterns = [
        "track", "analytics", "stat", "log", "beacon", "pixel",
        "metrics", "telemetry", "collect", "report"
    ]
    
    private let adsPatterns = [
        "ad", "ads", "advert", "banner", "sponsor", "promo",
        "marketing", "doubleclick", "googlesyndication"
    ]
    
    private let knownCompanyDomains: [String: [String]] = [
        "字节跳动": ["bytedance", "byteimg", "bytednsdoc", "bytecdn", "bytegoofy", "ibytedtos"],
        "腾讯": ["qq", "gtimg", "qpic", "myqcloud", "tencent", "weixin"],
        "阿里巴巴": ["alibaba", "alicdn", "aliyun", "taobao", "tmall", "alipay", "aliapp"],
        "百度": ["baidu", "bdimg", "bdstatic", "bcebos"],
        "网易": ["netease", "163", "126"],
        "新浪": ["sina", "sinaimg", "weibo"],
        "京东": ["jd", "jdcdn", "360buy"],
        "美团": ["meituan", "dpfile", "dianping"],
        "小红书": ["xiaohongshu", "xhscdn"],
        "快手": ["kuaishou", "gifshow", "yxixy"],
        "拼多多": ["pinduoduo", "yangkeduo"],
        "哔哩哔哩": ["bilibili", "bilivideo", "hdslb", "biliapi"],
        "爱奇艺": ["iqiyi", "qiyi", "71.am"],
        "优酷": ["youku", "ykimg", "tudou"],
        "滴滴": ["didi", "xiaojukeji"],
        "携程": ["ctrip", "c-ctrip"],
        "高德": ["amap", "autonavi"],
        "喜马拉雅": ["ximalaya", "xmcdn"]
    ]
    
    func analyze(_ domain: String) -> DomainAnalysisResult {
        let pattern = detectPattern(domain)
        let suggestions = suggestApps(for: domain)
        
        return DomainAnalysisResult(
            domain: domain,
            possibleApps: suggestions,
            domainPattern: pattern
        )
    }
    
    private func detectPattern(_ domain: String) -> DomainPattern {
        let lowerDomain = domain.lowercased()
        
        for pattern in cdnPatterns {
            if lowerDomain.contains(pattern) {
                return .cdn
            }
        }
        
        for pattern in apiPatterns {
            if lowerDomain.contains(pattern) {
                return .api
            }
        }
        
        for pattern in trackingPatterns {
            if lowerDomain.contains(pattern) {
                return .tracking
            }
        }
        
        for pattern in adsPatterns {
            if lowerDomain.contains(pattern) {
                return .ads
            }
        }
        
        if lowerDomain.contains("video") || lowerDomain.contains("stream") ||
           lowerDomain.contains("live") || lowerDomain.contains("vod") {
            return .media
        }
        
        return .unknown
    }
    
    private func suggestApps(for domain: String) -> [AppSuggestion] {
        var suggestions: [AppSuggestion] = []
        let lowerDomain = domain.lowercased()
        
        for (company, patterns) in knownCompanyDomains {
            for pattern in patterns {
                if lowerDomain.contains(pattern) {
                    let confidence = calculateConfidence(domain: lowerDomain, pattern: pattern)
                    suggestions.append(AppSuggestion(
                        appName: company,
                        confidence: confidence,
                        reason: "域名包含 '\(pattern)'"
                    ))
                    break
                }
            }
        }
        
        for mapping in AppMappingPresets.all {
            for existingDomain in mapping.domains {
                let cleanPattern = existingDomain.replacingOccurrences(of: "*.", with: "")
                let domainRoot = extractRootDomain(from: domain)
                let patternRoot = extractRootDomain(from: cleanPattern)
                
                if domainRoot == patternRoot {
                    continue
                }
                
                if levenshteinDistance(domainRoot, patternRoot) <= 2 {
                    suggestions.append(AppSuggestion(
                        appName: mapping.appName,
                        confidence: 0.6,
                        reason: "域名与 '\(cleanPattern)' 相似"
                    ))
                }
            }
        }
        
        return suggestions.sorted { $0.confidence > $1.confidence }
    }
    
    private func calculateConfidence(domain: String, pattern: String) -> Double {
        let parts = domain.split(separator: ".")
        
        for (index, part) in parts.enumerated() {
            if part.contains(pattern) {
                if index == parts.count - 2 {
                    return 0.95
                } else if index == parts.count - 1 {
                    return 0.9
                } else {
                    return 0.7
                }
            }
        }
        
        return 0.5
    }
    
    private func extractRootDomain(from domain: String) -> String {
        let parts = domain.split(separator: ".")
        if parts.count >= 2 {
            return String(parts[parts.count - 2])
        }
        return domain
    }
    
    private func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let s1 = Array(s1)
        let s2 = Array(s2)
        let m = s1.count
        let n = s2.count
        
        if m == 0 { return n }
        if n == 0 { return m }
        
        var dp = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: m + 1)
        
        for i in 0...m { dp[i][0] = i }
        for j in 0...n { dp[0][j] = j }
        
        for i in 1...m {
            for j in 1...n {
                if s1[i - 1] == s2[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                } else {
                    dp[i][j] = min(dp[i - 1][j - 1], dp[i - 1][j], dp[i][j - 1]) + 1
                }
            }
        }
        
        return dp[m][n]
    }
}

extension UnmatchedDomainTracker {
    
    func getStatistics() -> UnmatchedDomainStatistics {
        let allDomains = getAllUnmatchedDomains()
        let analyzer = DomainAnalyzer()
        
        var patternCounts: [DomainPattern: Int] = [:]
        var companyCounts: [String: Int] = [:]
        var totalRequests = 0
        var totalBytes: Int64 = 0
        
        for record in allDomains {
            totalRequests += record.requestCount
            totalBytes += record.totalBytes
            
            let analysis = analyzer.analyze(record.domain)
            patternCounts[analysis.domainPattern, default: 0] += 1
            
            if let topSuggestion = analysis.possibleApps.first {
                companyCounts[topSuggestion.appName, default: 0] += 1
            }
        }
        
        return UnmatchedDomainStatistics(
            totalDomains: allDomains.count,
            totalRequests: totalRequests,
            totalBytes: totalBytes,
            patternDistribution: patternCounts,
            companyDistribution: companyCounts,
            ignoredCount: allDomains.filter { $0.isIgnored }.count,
            assignedCount: allDomains.filter { $0.userAssignedApp != nil }.count
        )
    }
}

struct UnmatchedDomainStatistics {
    let totalDomains: Int
    let totalRequests: Int
    let totalBytes: Int64
    let patternDistribution: [DomainPattern: Int]
    let companyDistribution: [String: Int]
    let ignoredCount: Int
    let assignedCount: Int
}
