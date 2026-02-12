import Foundation

struct TrafficRecord: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let domain: String
    let appGroup: String?
    var uploadBytes: Int64
    var downloadBytes: Int64
    var connectionCount: Int
    let ruleMatched: String
    let action: String
    
    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        domain: String,
        appGroup: String? = nil,
        uploadBytes: Int64 = 0,
        downloadBytes: Int64 = 0,
        connectionCount: Int = 1,
        ruleMatched: String,
        action: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.domain = domain
        self.appGroup = appGroup
        self.uploadBytes = uploadBytes
        self.downloadBytes = downloadBytes
        self.connectionCount = connectionCount
        self.ruleMatched = ruleMatched
        self.action = action
    }
    
    var totalBytes: Int64 {
        return uploadBytes + downloadBytes
    }
    
    var isProxy: Bool {
        return action.lowercased() == "proxy"
    }
    
    var isDirect: Bool {
        return action.lowercased() == "direct"
    }
}

struct TrafficSummary: Codable {
    let appGroup: String
    var totalUpload: Int64
    var totalDownload: Int64
    var proxyUpload: Int64
    var proxyDownload: Int64
    var directUpload: Int64
    var directDownload: Int64
    var connectionCount: Int
    var lastUpdated: Date
    
    init(
        appGroup: String,
        totalUpload: Int64 = 0,
        totalDownload: Int64 = 0,
        proxyUpload: Int64 = 0,
        proxyDownload: Int64 = 0,
        directUpload: Int64 = 0,
        directDownload: Int64 = 0,
        connectionCount: Int = 0,
        lastUpdated: Date = Date()
    ) {
        self.appGroup = appGroup
        self.totalUpload = totalUpload
        self.totalDownload = totalDownload
        self.proxyUpload = proxyUpload
        self.proxyDownload = proxyDownload
        self.directUpload = directUpload
        self.directDownload = directDownload
        self.connectionCount = connectionCount
        self.lastUpdated = lastUpdated
    }
    
    var totalTraffic: Int64 {
        return totalUpload + totalDownload
    }
    
    var proxyTraffic: Int64 {
        return proxyUpload + proxyDownload
    }
    
    var directTraffic: Int64 {
        return directUpload + directDownload
    }
    
    var uploadPercentage: Double {
        guard totalTraffic > 0 else { return 0 }
        return Double(totalUpload) / Double(totalTraffic) * 100
    }
    
    var proxyPercentage: Double {
        guard totalTraffic > 0 else { return 0 }
        return Double(proxyTraffic) / Double(totalTraffic) * 100
    }
    
    mutating func addRecord(_ record: TrafficRecord) {
        totalUpload += record.uploadBytes
        totalDownload += record.downloadBytes
        connectionCount += record.connectionCount
        
        if record.isProxy {
            proxyUpload += record.uploadBytes
            proxyDownload += record.downloadBytes
        } else {
            directUpload += record.uploadBytes
            directDownload += record.downloadBytes
        }
        
        lastUpdated = Date()
    }
}

struct DailyTrafficSummary: Codable, Identifiable {
    var id: String { dateString }
    let dateString: String
    var totalUpload: Int64
    var totalDownload: Int64
    var proxyUpload: Int64
    var proxyDownload: Int64
    var directUpload: Int64
    var directDownload: Int64
    var connectionCount: Int
    var appGroupSummaries: [String: TrafficSummary]
    
    init(
        date: Date = Date(),
        totalUpload: Int64 = 0,
        totalDownload: Int64 = 0,
        proxyUpload: Int64 = 0,
        proxyDownload: Int64 = 0,
        directUpload: Int64 = 0,
        directDownload: Int64 = 0,
        connectionCount: Int = 0,
        appGroupSummaries: [String: TrafficSummary] = [:]
    ) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        self.dateString = formatter.string(from: date)
        self.totalUpload = totalUpload
        self.totalDownload = totalDownload
        self.proxyUpload = proxyUpload
        self.proxyDownload = proxyDownload
        self.directUpload = directUpload
        self.directDownload = directDownload
        self.connectionCount = connectionCount
        self.appGroupSummaries = appGroupSummaries
    }
    
    var totalTraffic: Int64 {
        return totalUpload + totalDownload
    }
    
    mutating func addRecord(_ record: TrafficRecord) {
        totalUpload += record.uploadBytes
        totalDownload += record.downloadBytes
        connectionCount += record.connectionCount
        
        if record.isProxy {
            proxyUpload += record.uploadBytes
            proxyDownload += record.downloadBytes
        } else {
            directUpload += record.uploadBytes
            directDownload += record.downloadBytes
        }
        
        if let appGroup = record.appGroup {
            if var summary = appGroupSummaries[appGroup] {
                summary.addRecord(record)
                appGroupSummaries[appGroup] = summary
            } else {
                var newSummary = TrafficSummary(appGroup: appGroup)
                newSummary.addRecord(record)
                appGroupSummaries[appGroup] = newSummary
            }
        }
    }
}

enum TrafficUnit: String {
    case bytes = "B"
    case kilobytes = "KB"
    case megabytes = "MB"
    case gigabytes = "GB"
    
    static func format(_ bytes: Int64) -> String {
        let kb = Double(bytes) / 1024
        let mb = kb / 1024
        let gb = mb / 1024
        
        if gb >= 1 {
            return String(format: "%.2f GB", gb)
        } else if mb >= 1 {
            return String(format: "%.2f MB", mb)
        } else if kb >= 1 {
            return String(format: "%.2f KB", kb)
        } else {
            return "\(bytes) B"
        }
    }
}
