import Foundation
import SQLite3

final class TrafficStorage {
    
    static let shared = TrafficStorage()
    
    private let appGroupIdentifier = "group.com.simplerouter.shared"
    private let databaseFileName = "traffic.sqlite"
    
    private var db: OpaquePointer?
    
    private var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }
    
    private init() {
        setupDatabase()
    }
    
    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }
    
    // MARK: - Database Setup
    
    private func setupDatabase() {
        guard let containerURL = sharedContainerURL else {
            return
        }
        
        let dbPath = containerURL.appendingPathComponent(databaseFileName).path
        
        if sqlite3_open(dbPath, &db) != SQLITE_OK {
            return
        }
        
        createTables()
    }
    
    private func createTables() {
        let createTrafficRecordsTable = """
            CREATE TABLE IF NOT EXISTS traffic_records (
                id TEXT PRIMARY KEY,
                timestamp REAL NOT NULL,
                domain TEXT NOT NULL,
                app_group TEXT,
                upload_bytes INTEGER NOT NULL,
                download_bytes INTEGER NOT NULL,
                connection_count INTEGER NOT NULL,
                rule_matched TEXT,
                action TEXT NOT NULL
            );
            """
        
        let createIndexes = """
            CREATE INDEX IF NOT EXISTS idx_timestamp ON traffic_records(timestamp);
            CREATE INDEX IF NOT EXISTS idx_domain ON traffic_records(domain);
            CREATE INDEX IF NOT EXISTS idx_app_group ON traffic_records(app_group);
            """
        
        executeSQL(createTrafficRecordsTable)
        executeSQL(createIndexes)
    }
    
    private func executeSQL(_ sql: String) {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let errMsg = errMsg {
                sqlite3_free(errMsg)
            }
        }
    }
    
    // MARK: - Traffic Record Operations
    
    func saveTrafficRecord(_ record: TrafficRecord) throws {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        let sql = """
            INSERT OR REPLACE INTO traffic_records 
            (id, timestamp, domain, app_group, upload_bytes, download_bytes, connection_count, rule_matched, action)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
        
        var statement: OpaquePointer?
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw TrafficStorageError.prepareFailed
        }
        
        defer { sqlite3_finalize(statement) }
        
        sqlite3_bind_text(statement, 1, record.id.uuidString, -1, nil)
        sqlite3_bind_double(statement, 2, record.timestamp.timeIntervalSince1970)
        sqlite3_bind_text(statement, 3, record.domain, -1, nil)
        if let appGroup = record.appGroup {
            sqlite3_bind_text(statement, 4, appGroup, -1, nil)
        } else {
            sqlite3_bind_null(statement, 4)
        }
        sqlite3_bind_int64(statement, 5, record.uploadBytes)
        sqlite3_bind_int64(statement, 6, record.downloadBytes)
        sqlite3_bind_int(statement, 7, Int32(record.connectionCount))
        if let ruleMatched = record.ruleMatched {
            sqlite3_bind_text(statement, 8, ruleMatched, -1, nil)
        } else {
            sqlite3_bind_null(statement, 8)
        }
        sqlite3_bind_text(statement, 9, record.action, -1, nil)
        
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw TrafficStorageError.insertFailed
        }
    }
    
    func fetchTrafficRecords(from startDate: Date, to endDate: Date) throws -> [TrafficRecord] {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        let sql = """
            SELECT id, timestamp, domain, app_group, upload_bytes, download_bytes, connection_count, rule_matched, action
            FROM traffic_records
            WHERE timestamp >= ? AND timestamp <= ?
            ORDER BY timestamp DESC;
            """
        
        var statement: OpaquePointer?
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw TrafficStorageError.prepareFailed
        }
        
        defer { sqlite3_finalize(statement) }
        
        sqlite3_bind_double(statement, 1, startDate.timeIntervalSince1970)
        sqlite3_bind_double(statement, 2, endDate.timeIntervalSince1970)
        
        var records: [TrafficRecord] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let record = parseTrafficRecord(from: statement) {
                records.append(record)
            }
        }
        
        return records
    }
    
    func fetchTrafficRecordsByAppGroup(_ appGroup: String, from startDate: Date, to endDate: Date) throws -> [TrafficRecord] {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        let sql = """
            SELECT id, timestamp, domain, app_group, upload_bytes, download_bytes, connection_count, rule_matched, action
            FROM traffic_records
            WHERE app_group = ? AND timestamp >= ? AND timestamp <= ?
            ORDER BY timestamp DESC;
            """
        
        var statement: OpaquePointer?
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw TrafficStorageError.prepareFailed
        }
        
        defer { sqlite3_finalize(statement) }
        
        sqlite3_bind_text(statement, 1, appGroup, -1, nil)
        sqlite3_bind_double(statement, 2, startDate.timeIntervalSince1970)
        sqlite3_bind_double(statement, 3, endDate.timeIntervalSince1970)
        
        var records: [TrafficRecord] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let record = parseTrafficRecord(from: statement) {
                records.append(record)
            }
        }
        
        return records
    }
    
    private func parseTrafficRecord(from statement: OpaquePointer?) -> TrafficRecord? {
        guard let statement = statement else { return nil }
        
        guard let idCStr = sqlite3_column_text(statement, 0),
              let id = UUID(uuidString: String(cString: idCStr)) else {
            return nil
        }
        
        let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
        
        guard let domainCStr = sqlite3_column_text(statement, 2) else {
            return nil
        }
        let domain = String(cString: domainCStr)
        
        var appGroup: String?
        if let appGroupCStr = sqlite3_column_text(statement, 3) {
            appGroup = String(cString: appGroupCStr)
        }
        
        let uploadBytes = sqlite3_column_int64(statement, 4)
        let downloadBytes = sqlite3_column_int64(statement, 5)
        let connectionCount = Int(sqlite3_column_int(statement, 6))
        
        var ruleMatched: String?
        if let ruleMatchedCStr = sqlite3_column_text(statement, 7) {
            ruleMatched = String(cString: ruleMatchedCStr)
        }
        
        guard let actionCStr = sqlite3_column_text(statement, 8) else {
            return nil
        }
        let action = String(cString: actionCStr)
        
        return TrafficRecord(
            id: id,
            timestamp: timestamp,
            domain: domain,
            appGroup: appGroup,
            uploadBytes: uploadBytes,
            downloadBytes: downloadBytes,
            connectionCount: connectionCount,
            ruleMatched: ruleMatched,
            action: action
        )
    }
    
    // MARK: - Traffic Summary
    
    func getTrafficSummary(from startDate: Date, to endDate: Date) throws -> [TrafficSummary] {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        let sql = """
            SELECT 
                COALESCE(app_group, 'Unknown') as app_group,
                SUM(upload_bytes) as total_upload,
                SUM(download_bytes) as total_download,
                SUM(CASE WHEN action = 'proxy' THEN upload_bytes ELSE 0 END) as proxy_upload,
                SUM(CASE WHEN action = 'proxy' THEN download_bytes ELSE 0 END) as proxy_download,
                SUM(CASE WHEN action = 'direct' THEN upload_bytes ELSE 0 END) as direct_upload,
                SUM(CASE WHEN action = 'direct' THEN download_bytes ELSE 0 END) as direct_download
            FROM traffic_records
            WHERE timestamp >= ? AND timestamp <= ?
            GROUP BY app_group
            ORDER BY (total_upload + total_download) DESC;
            """
        
        var statement: OpaquePointer?
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw TrafficStorageError.prepareFailed
        }
        
        defer { sqlite3_finalize(statement) }
        
        sqlite3_bind_double(statement, 1, startDate.timeIntervalSince1970)
        sqlite3_bind_double(statement, 2, endDate.timeIntervalSince1970)
        
        var summaries: [TrafficSummary] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let appGroupCStr = sqlite3_column_text(statement, 0) else {
                continue
            }
            let appGroup = String(cString: appGroupCStr)
            
            let summary = TrafficSummary(
                appGroup: appGroup,
                totalUpload: sqlite3_column_int64(statement, 1),
                totalDownload: sqlite3_column_int64(statement, 2),
                proxyUpload: sqlite3_column_int64(statement, 3),
                proxyDownload: sqlite3_column_int64(statement, 4),
                directUpload: sqlite3_column_int64(statement, 5),
                directDownload: sqlite3_column_int64(statement, 6)
            )
            summaries.append(summary)
        }
        
        return summaries
    }
    
    func getTotalTraffic(from startDate: Date, to endDate: Date) throws -> (upload: Int64, download: Int64) {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        let sql = """
            SELECT SUM(upload_bytes), SUM(download_bytes)
            FROM traffic_records
            WHERE timestamp >= ? AND timestamp <= ?;
            """
        
        var statement: OpaquePointer?
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw TrafficStorageError.prepareFailed
        }
        
        defer { sqlite3_finalize(statement) }
        
        sqlite3_bind_double(statement, 1, startDate.timeIntervalSince1970)
        sqlite3_bind_double(statement, 2, endDate.timeIntervalSince1970)
        
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return (0, 0)
        }
        
        let upload = sqlite3_column_int64(statement, 0)
        let download = sqlite3_column_int64(statement, 1)
        
        return (upload, download)
    }
    
    // MARK: - Cleanup
    
    func deleteOldRecords(before date: Date) throws {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        let sql = "DELETE FROM traffic_records WHERE timestamp < ?;"
        
        var statement: OpaquePointer?
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw TrafficStorageError.prepareFailed
        }
        
        defer { sqlite3_finalize(statement) }
        
        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
        
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw TrafficStorageError.deleteFailed
        }
    }
    
    func clearAllRecords() throws {
        guard db != nil else {
            throw StorageError.appGroupNotAvailable
        }
        
        executeSQL("DELETE FROM traffic_records;")
    }
}

// MARK: - Traffic Storage Error

enum TrafficStorageError: LocalizedError {
    case prepareFailed
    case insertFailed
    case queryFailed
    case deleteFailed
    
    var errorDescription: String? {
        switch self {
        case .prepareFailed:
            return "Failed to prepare SQL statement"
        case .insertFailed:
            return "Failed to insert traffic record"
        case .queryFailed:
            return "Failed to query traffic records"
        case .deleteFailed:
            return "Failed to delete traffic records"
        }
    }
}

// MARK: - Models

struct TrafficRecord: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let domain: String
    let appGroup: String?
    let uploadBytes: Int64
    let downloadBytes: Int64
    let connectionCount: Int
    let ruleMatched: String?
    let action: String
    
    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        domain: String,
        appGroup: String? = nil,
        uploadBytes: Int64,
        downloadBytes: Int64,
        connectionCount: Int,
        ruleMatched: String? = nil,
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
}

struct TrafficSummary {
    let appGroup: String
    let totalUpload: Int64
    let totalDownload: Int64
    let proxyUpload: Int64
    let proxyDownload: Int64
    let directUpload: Int64
    let directDownload: Int64
    
    var totalTraffic: Int64 {
        totalUpload + totalDownload
    }
    
    var proxyTraffic: Int64 {
        proxyUpload + proxyDownload
    }
    
    var directTraffic: Int64 {
        directUpload + directDownload
    }
}

// MARK: - Date Helpers

extension TrafficStorage {
    
    func getTodayTraffic() throws -> (upload: Int64, download: Int64) {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? Date()
        return try getTotalTraffic(from: startOfDay, to: endOfDay)
    }
    
    func getThisWeekTraffic() throws -> (upload: Int64, download: Int64) {
        let calendar = Calendar.current
        guard let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())) else {
            return (0, 0)
        }
        let endOfWeek = calendar.date(byAdding: .weekOfYear, value: 1, to: startOfWeek) ?? Date()
        return try getTotalTraffic(from: startOfWeek, to: endOfWeek)
    }
    
    func getThisMonthTraffic() throws -> (upload: Int64, download: Int64) {
        let calendar = Calendar.current
        guard let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) else {
            return (0, 0)
        }
        let endOfMonth = calendar.date(byAdding: .month, value: 1, to: startOfMonth) ?? Date()
        return try getTotalTraffic(from: startOfMonth, to: endOfMonth)
    }
    
    func getTodaySummary() throws -> [TrafficSummary] {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? Date()
        return try getTrafficSummary(from: startOfDay, to: endOfDay)
    }
}
