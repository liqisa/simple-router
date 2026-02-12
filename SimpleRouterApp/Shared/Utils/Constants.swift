import Foundation

enum Constants {
    enum AppGroup {
        static let identifier = "group.com.simplerouter.shared"
        
        static var containerURL: URL? {
            return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
        }
        
        static var userDefaults: UserDefaults? {
            return UserDefaults(suiteName: identifier)
        }
    }
    
    enum Network {
        static let defaultTimeout: TimeInterval = 30.0
        static let maxRetryCount = 3
        static let retryDelay: TimeInterval = 1.0
    }
    
    enum Storage {
        static let configFileName = "config.json"
        static let rulesFileName = "rules.json"
        static let cacheDirectoryName = "cache"
    }
    
    enum Notification {
        static let configDidChange = Foundation.Notification.Name("com.simplerouter.configDidChange")
        static let connectionStatusDidChange = Foundation.Notification.Name("com.simplerouter.connectionStatusDidChange")
        static let vpnStatusDidChange = Foundation.Notification.Name("com.simplerouter.vpnStatusDidChange")
    }
    
    enum KeychainKeys {
        static let serviceName = "com.simplerouter.keychain"
        static let vpnPassword = "vpnPassword"
        static let authToken = "authToken"
    }
    
    enum UserDefaultsKeys {
        static let isFirstLaunch = "isFirstLaunch"
        static let lastSelectedServer = "lastSelectedServer"
        static let autoConnect = "autoConnect"
        static let selectedProtocol = "selectedProtocol"
    }
}
