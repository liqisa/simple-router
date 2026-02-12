import Foundation

struct AppDomainMapping: Codable, Identifiable, Equatable {
    var id: UUID
    let appName: String
    let bundleId: String
    var domains: [String]
    var iconName: String?
    var category: AppCategory
    var isBuiltIn: Bool
    var isEnabled: Bool
    var createdAt: Date
    var updatedAt: Date
    
    init(
        id: UUID = UUID(),
        appName: String,
        bundleId: String,
        domains: [String],
        iconName: String? = nil,
        category: AppCategory = .other,
        isBuiltIn: Bool = false,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.appName = appName
        self.bundleId = bundleId
        self.domains = domains
        self.iconName = iconName
        self.category = category
        self.isBuiltIn = isBuiltIn
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    func matchesDomain(_ domain: String) -> Bool {
        let lowerDomain = domain.lowercased()
        for pattern in domains {
            let lowerPattern = pattern.lowercased()
            if lowerPattern.hasPrefix("*.") {
                let suffix = String(lowerPattern.dropFirst(2))
                if lowerDomain == suffix || lowerDomain.hasSuffix("." + suffix) {
                    return true
                }
            } else if lowerDomain == lowerPattern {
                return true
            }
        }
        return false
    }
}

enum AppCategory: String, Codable, CaseIterable {
    case social
    case video
    case music
    case shopping
    case news
    case tools
    case games
    case finance
    case travel
    case education
    case other
    
    var displayName: String {
        switch self {
        case .social: return "社交"
        case .video: return "视频"
        case .music: return "音乐"
        case .shopping: return "购物"
        case .news: return "新闻"
        case .tools: return "工具"
        case .games: return "游戏"
        case .finance: return "金融"
        case .travel: return "旅行"
        case .education: return "教育"
        case .other: return "其他"
        }
    }
}

struct AppMappingConfigFile: Codable {
    let version: String
    let lastUpdated: String
    let mappings: [AppMappingEntry]
}

struct AppMappingEntry: Codable {
    let appName: String
    let bundleId: String
    let domains: [String]
    let category: String
    let iconName: String?
    
    func toAppDomainMapping() -> AppDomainMapping {
        let cat = AppCategory(rawValue: category) ?? .other
        return AppDomainMapping(
            appName: appName,
            bundleId: bundleId,
            domains: domains,
            iconName: iconName ?? appName.lowercased().replacingOccurrences(of: " ", with: "_"),
            category: cat,
            isBuiltIn: true,
            isEnabled: true
        )
    }
}

class AppMappingManager {
    static let shared = AppMappingManager()
    
    private var cachedMappings: [AppDomainMapping]?
    private let lock = NSLock()
    
    private init() {}
    
    var all: [AppDomainMapping] {
        lock.lock()
        defer { lock.unlock() }
        
        if let cached = cachedMappings {
            return cached
        }
        
        let mappings = loadMappings()
        cachedMappings = mappings
        return mappings
    }
    
    func reloadMappings() {
        lock.lock()
        defer { lock.unlock() }
        cachedMappings = nil
    }
    
    func findApp(forDomain domain: String) -> AppDomainMapping? {
        return all.first { $0.matchesDomain(domain) }
    }
    
    func apps(inCategory category: AppCategory) -> [AppDomainMapping] {
        return all.filter { $0.category == category }
    }
    
    private func loadMappings() -> [AppDomainMapping] {
        if let customMappings = loadFromUserConfig() {
            return customMappings
        }
        
        if let bundledMappings = loadFromBundle() {
            return bundledMappings
        }
        
        return AppMappingPresets.fallbackMappings
    }
    
    private func loadFromUserConfig() -> [AppDomainMapping]? {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Constants.AppGroup.identifier
        ) else {
            return nil
        }
        
        let configURL = containerURL.appendingPathComponent("app_mappings.json")
        
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            return nil
        }
        
        do {
            let data = try Data(contentsOf: configURL)
            let config = try JSONDecoder().decode(AppMappingConfigFile.self, from: data)
            return config.mappings.map { $0.toAppDomainMapping() }
        } catch {
            Logger.shared.error("Failed to load user app mappings: \(error)")
            return nil
        }
    }
    
    private func loadFromBundle() -> [AppDomainMapping]? {
        guard let bundleURL = Bundle.main.url(forResource: "app_mappings", withExtension: "json") else {
            return nil
        }
        
        do {
            let data = try Data(contentsOf: bundleURL)
            let config = try JSONDecoder().decode(AppMappingConfigFile.self, from: data)
            return config.mappings.map { $0.toAppDomainMapping() }
        } catch {
            Logger.shared.error("Failed to load bundled app mappings: \(error)")
            return nil
        }
    }
    
    func saveCustomMappings(_ mappings: [AppDomainMapping]) throws {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Constants.AppGroup.identifier
        ) else {
            throw AppMappingError.noContainer
        }
        
        let entries = mappings.map { mapping in
            AppMappingEntry(
                appName: mapping.appName,
                bundleId: mapping.bundleId,
                domains: mapping.domains,
                category: mapping.category.rawValue,
                iconName: mapping.iconName
            )
        }
        
        let config = AppMappingConfigFile(
            version: "1.0.0",
            lastUpdated: ISO8601DateFormatter().string(from: Date()),
            mappings: entries
        )
        
        let configURL = containerURL.appendingPathComponent("app_mappings.json")
        let data = try JSONEncoder().encode(config)
        try data.write(to: configURL)
        
        reloadMappings()
    }
    
    func importMappings(from url: URL) throws {
        let data = try Data(contentsOf: url)
        let config = try JSONDecoder().decode(AppMappingConfigFile.self, from: data)
        let mappings = config.mappings.map { $0.toAppDomainMapping() }
        try saveCustomMappings(mappings)
    }
    
    func exportMappings(to url: URL) throws {
        let entries = all.map { mapping in
            AppMappingEntry(
                appName: mapping.appName,
                bundleId: mapping.bundleId,
                domains: mapping.domains,
                category: mapping.category.rawValue,
                iconName: mapping.iconName
            )
        }
        
        let config = AppMappingConfigFile(
            version: "1.0.0",
            lastUpdated: ISO8601DateFormatter().string(from: Date()),
            mappings: entries
        )
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: url)
    }
    
    func resetToDefaults() throws {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Constants.AppGroup.identifier
        ) else {
            return
        }
        
        let configURL = containerURL.appendingPathComponent("app_mappings.json")
        
        if FileManager.default.fileExists(atPath: configURL.path) {
            try FileManager.default.removeItem(at: configURL)
        }
        
        reloadMappings()
    }
}

enum AppMappingError: Error {
    case noContainer
    case invalidFormat
    case saveFailed
}

struct AppMappingPresets {
    static var all: [AppDomainMapping] {
        return AppMappingManager.shared.all
    }
    
    static func findApp(forDomain domain: String) -> AppDomainMapping? {
        return AppMappingManager.shared.findApp(forDomain: domain)
    }
    
    static func apps(inCategory category: AppCategory) -> [AppDomainMapping] {
        return AppMappingManager.shared.apps(inCategory: category)
    }
    
    static let fallbackMappings: [AppDomainMapping] = [
        AppDomainMapping(appName: "小红书", bundleId: "com.xingin.discover",
            domains: ["*.xiaohongshu.com", "*.xhscdn.com", "*.xiaohongshu.net"],
            iconName: "xiaohongshu", category: .social, isBuiltIn: true),
        AppDomainMapping(appName: "抖音", bundleId: "com.ss.iphone.ugc.Aweme",
            domains: ["*.douyin.com", "*.douyincdn.com", "*.bytedance.com", "*.bytednsdoc.com", "*.byteimg.com"],
            iconName: "douyin", category: .video, isBuiltIn: true),
        AppDomainMapping(appName: "微信", bundleId: "com.tencent.xin",
            domains: ["*.weixin.qq.com", "*.wechat.com", "*.wx.qq.com", "*.weixin.com"],
            iconName: "wechat", category: .social, isBuiltIn: true),
        AppDomainMapping(appName: "淘宝", bundleId: "com.taobao.taobao4iphone",
            domains: ["*.taobao.com", "*.tbcdn.cn", "*.alicdn.com", "*.taobaocdn.com"],
            iconName: "taobao", category: .shopping, isBuiltIn: true),
        AppDomainMapping(appName: "京东", bundleId: "com.jd.jingrui",
            domains: ["*.jd.com", "*.jdcdn.com", "*.360buyimg.com", "*.jd.hk"],
            iconName: "jd", category: .shopping, isBuiltIn: true),
        AppDomainMapping(appName: "哔哩哔哩", bundleId: "tv.danmaku.bilianime",
            domains: ["*.bilibili.com", "*.bilivideo.com", "*.biliapi.net", "*.hdslb.com"],
            iconName: "bilibili", category: .video, isBuiltIn: true),
        AppDomainMapping(appName: "微博", bundleId: "com.sina.weibo",
            domains: ["*.weibo.com", "*.sinaimg.cn", "*.weibo.cn", "*.sina.com.cn"],
            iconName: "weibo", category: .social, isBuiltIn: true),
        AppDomainMapping(appName: "知乎", bundleId: "com.zhihu.ios",
            domains: ["*.zhihu.com", "*.zhimg.com"],
            iconName: "zhihu", category: .social, isBuiltIn: true),
        AppDomainMapping(appName: "网易云音乐", bundleId: "com.netease.cloudmusic",
            domains: ["*.163.com", "*.netease.com", "*.music.126.net"],
            iconName: "netease_music", category: .music, isBuiltIn: true),
        AppDomainMapping(appName: "QQ", bundleId: "com.tencent.mqq",
            domains: ["*.qq.com", "*.gtimg.cn", "*.qpic.cn"],
            iconName: "qq", category: .social, isBuiltIn: true),
        AppDomainMapping(appName: "支付宝", bundleId: "com.alipay.iphoneclient",
            domains: ["*.alipay.com", "*.alipayobjects.com"],
            iconName: "alipay", category: .finance, isBuiltIn: true),
        AppDomainMapping(appName: "美团", bundleId: "com.meituan.imeituan",
            domains: ["*.meituan.com", "*.meituan.net", "*.dpfile.com"],
            iconName: "meituan", category: .shopping, isBuiltIn: true),
        AppDomainMapping(appName: "饿了么", bundleId: "me.ele.ios.eleme",
            domains: ["*.ele.me", "*.elemecdn.com"],
            iconName: "eleme", category: .shopping, isBuiltIn: true),
        AppDomainMapping(appName: "今日头条", bundleId: "com.ss.iphone.article.News",
            domains: ["*.toutiao.com", "*.toutiaoimg.com", "*.pstatp.com"],
            iconName: "toutiao", category: .news, isBuiltIn: true),
        AppDomainMapping(appName: "腾讯视频", bundleId: "com.tencent.live4iphone",
            domains: ["*.qq.com", "*.video.qq.com", "*.v.qq.com"],
            iconName: "tencent_video", category: .video, isBuiltIn: true),
        AppDomainMapping(appName: "爱奇艺", bundleId: "com.qiyi.iphone",
            domains: ["*.iqiyi.com", "*.iqiyipic.com", "*.71.am"],
            iconName: "iqiyi", category: .video, isBuiltIn: true),
        AppDomainMapping(appName: "优酷", bundleId: "com.youku.YouKu",
            domains: ["*.youku.com", "*.ykimg.com"],
            iconName: "youku", category: .video, isBuiltIn: true),
        AppDomainMapping(appName: "网易新闻", bundleId: "com.netease.news",
            domains: ["*.163.com", "*.netease.com"],
            iconName: "netease_news", category: .news, isBuiltIn: true),
        AppDomainMapping(appName: "快手", bundleId: "com.jiangjia.gif",
            domains: ["*.kuaishou.com", "*.gifshow.com", "*.yxixy.com"],
            iconName: "kuaishou", category: .video, isBuiltIn: true),
        AppDomainMapping(appName: "拼多多", bundleId: "com.xunmeng.pinduoduo",
            domains: ["*.pinduoduo.com", "*.yangkeduo.com"],
            iconName: "pinduoduo", category: .shopping, isBuiltIn: true),
        AppDomainMapping(appName: "滴滴出行", bundleId: "com.sdu.didi.gsui",
            domains: ["*.didiglobal.com", "*.didistatic.com", "*.xiaojukeji.com"],
            iconName: "didi", category: .travel, isBuiltIn: true),
        AppDomainMapping(appName: "高德地图", bundleId: "com.autonavi.amap",
            domains: ["*.amap.com", "*.autonavi.com"],
            iconName: "amap", category: .travel, isBuiltIn: true),
        AppDomainMapping(appName: "百度地图", bundleId: "com.baidu.map",
            domains: ["*.baidu.com", "*.bdimg.com", "*.bdstatic.com"],
            iconName: "baidu_map", category: .travel, isBuiltIn: true),
        AppDomainMapping(appName: "携程旅行", bundleId: "ctrip.com",
            domains: ["*.ctrip.com", "*.c-ctrip.com"],
            iconName: "ctrip", category: .travel, isBuiltIn: true),
        AppDomainMapping(appName: "喜马拉雅", bundleId: "com.gemd.iting",
            domains: ["*.ximalaya.com", "*.xmcdn.com"],
            iconName: "ximalaya", category: .music, isBuiltIn: true)
    ]
}
