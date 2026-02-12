import Foundation
import os.log

enum LogLevel: Int, Comparable {
    case debug = 0
    case info = 1
    case warning = 2
    case error = 3
    
    static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
    
    var prefix: String {
        switch self {
        case .debug: return "🔍 [DEBUG]"
        case .info: return "ℹ️ [INFO]"
        case .warning: return "⚠️ [WARNING]"
        case .error: return "❌ [ERROR]"
        }
    }
    
    var osLogType: OSLogType {
        switch self {
        case .debug: return .debug
        case .info: return .info
        case .warning: return .default
        case .error: return .error
        }
    }
}

final class Logger {
    static let shared = Logger()
    
    private let osLog: OSLog
    private var minimumLevel: LogLevel = .debug
    private let dateFormatter: DateFormatter
    private let queue = DispatchQueue(label: "com.simplerouter.logger", qos: .utility)
    
    private init() {
        osLog = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "com.simplerouter", category: "general")
        dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    }
    
    func setMinimumLevel(_ level: LogLevel) {
        queue.async { [weak self] in
            self?.minimumLevel = level
        }
    }
    
    func debug(_ message: @autoclosure () -> String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .debug, message: message(), file: file, function: function, line: line)
    }
    
    func info(_ message: @autoclosure () -> String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .info, message: message(), file: file, function: function, line: line)
    }
    
    func warning(_ message: @autoclosure () -> String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .warning, message: message(), file: file, function: function, line: line)
    }
    
    func error(_ message: @autoclosure () -> String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .error, message: message(), file: file, function: function, line: line)
    }
    
    private func log(level: LogLevel, message: String, file: String, function: String, line: Int) {
        guard level >= minimumLevel else { return }
        
        let fileName = (file as NSString).lastPathComponent
        let timestamp = dateFormatter.string(from: Date())
        let formattedMessage = "\(timestamp) \(level.prefix) [\(fileName):\(line)] \(function) - \(message)"
        
        queue.async { [weak self] in
            guard let self = self else { return }
            os_log("%{public}@", log: self.osLog, type: level.osLogType, formattedMessage)
            #if DEBUG
            print(formattedMessage)
            #endif
        }
    }
}
