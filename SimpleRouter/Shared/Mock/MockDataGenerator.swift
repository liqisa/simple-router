import Foundation

#if DEBUG

class MockDataGenerator {
    static let shared = MockDataGenerator()
    
    private init() {}
    
    func generateTrafficSummaries() -> [TrafficSummary] {
        return [
            TrafficSummary(
                appGroup: "小红书",
                totalUpload: 15_234_567,
                totalDownload: 89_456_123,
                proxyUpload: 0,
                proxyDownload: 0,
                directUpload: 15_234_567,
                directDownload: 89_456_123
            ),
            TrafficSummary(
                appGroup: "抖音",
                totalUpload: 8_765_432,
                totalDownload: 234_567_890,
                proxyUpload: 0,
                proxyDownload: 0,
                directUpload: 8_765_432,
                directDownload: 234_567_890
            ),
            TrafficSummary(
                appGroup: "微信",
                totalUpload: 45_678_901,
                totalDownload: 123_456_789,
                proxyUpload: 45_678_901,
                proxyDownload: 123_456_789,
                directUpload: 0,
                directDownload: 0
            ),
            TrafficSummary(
                appGroup: "YouTube",
                totalUpload: 2_345_678,
                totalDownload: 567_890_123,
                proxyUpload: 2_345_678,
                proxyDownload: 567_890_123,
                directUpload: 0,
                directDownload: 0
            ),
            TrafficSummary(
                appGroup: "Google",
                totalUpload: 1_234_567,
                totalDownload: 34_567_890,
                proxyUpload: 1_234_567,
                proxyDownload: 34_567_890,
                directUpload: 0,
                directDownload: 0
            ),
            TrafficSummary(
                appGroup: "哔哩哔哩",
                totalUpload: 3_456_789,
                totalDownload: 178_901_234,
                proxyUpload: 0,
                proxyDownload: 0,
                directUpload: 3_456_789,
                directDownload: 178_901_234
            ),
            TrafficSummary(
                appGroup: "淘宝",
                totalUpload: 12_345_678,
                totalDownload: 67_890_123,
                proxyUpload: 0,
                proxyDownload: 0,
                directUpload: 12_345_678,
                directDownload: 67_890_123
            ),
            TrafficSummary(
                appGroup: "Twitter",
                totalUpload: 5_678_901,
                totalDownload: 45_678_901,
                proxyUpload: 5_678_901,
                proxyDownload: 45_678_901,
                directUpload: 0,
                directDownload: 0
            )
        ]
    }
    
    func generateTrafficRecords(for appGroup: String) -> [TrafficRecord] {
        let domains: [String]
        let isProxy: Bool
        
        switch appGroup {
        case "小红书":
            domains = ["api.xiaohongshu.com", "www.xiaohongshu.com", "ci.xiaohongshu.com", "edith.xiaohongshu.com"]
            isProxy = false
        case "抖音":
            domains = ["api.douyin.com", "www.douyin.com", "v.douyin.com", "cdn.douyin.com"]
            isProxy = false
        case "微信":
            domains = ["weixin.qq.com", "mp.weixin.qq.com", "wx.qq.com", "res.wx.qq.com"]
            isProxy = true
        case "YouTube":
            domains = ["www.youtube.com", "m.youtube.com", "i.ytimg.com", "yt3.ggpht.com"]
            isProxy = true
        case "Google":
            domains = ["www.google.com", "apis.google.com", "fonts.googleapis.com", "ssl.gstatic.com"]
            isProxy = true
        case "哔哩哔哩":
            domains = ["api.bilibili.com", "www.bilibili.com", "i0.hdslb.com", "cn-hbsjz-ct-01-12.bilivideo.com"]
            isProxy = false
        case "淘宝":
            domains = ["www.taobao.com", "h5api.taobao.com", "img.alicdn.com", "g.alicdn.com"]
            isProxy = false
        case "Twitter":
            domains = ["twitter.com", "api.twitter.com", "abs.twimg.com", "pbs.twimg.com"]
            isProxy = true
        default:
            domains = ["unknown.com"]
            isProxy = false
        }
        
        return domains.enumerated().map { index, domain in
            let baseUpload = Int64.random(in: 100_000...10_000_000)
            let baseDownload = Int64.random(in: 1_000_000...100_000_000)
            let connections = Int.random(in: 10...500)
            
            return TrafficRecord(
                id: UUID(),
                timestamp: Date().addingTimeInterval(-Double.random(in: 0...86400)),
                domain: domain,
                appGroup: appGroup,
                uploadBytes: baseUpload,
                downloadBytes: baseDownload,
                connectionCount: connections,
                ruleMatched: isProxy ? "PROXY" : "DIRECT",
                action: isProxy ? "proxy" : "direct"
            )
        }
    }
    
    func generateUnmatchedDomains() -> [UnmatchedDomainRecord] {
        let domains = [
            ("api.newapp.com", "未知", 156, Int64(2_345_678)),
            ("cdn.example.net", "CDN", 89, Int64(45_678_901)),
            ("track.analytics.io", "追踪", 234, Int64(567_890)),
            ("ad.someservice.com", "广告", 67, Int64(123_456)),
            ("static.unknown.cn", "CDN", 445, Int64(78_901_234)),
            ("api.bytedance.net", "字节跳动", 123, Int64(34_567_890)),
            ("img.tencentcdn.com", "腾讯", 567, Int64(123_456_789)),
            ("stream.video.com", "媒体", 89, Int64(234_567_890))
        ]
        
        return domains.map { (domain, suggested, count, bytes) in
            UnmatchedDomainRecord(
                id: UUID(),
                domain: domain,
                firstSeenAt: Date().addingTimeInterval(-Double.random(in: 86400...604800)),
                lastSeenAt: Date().addingTimeInterval(-Double.random(in: 0...3600)),
                requestCount: count,
                totalBytes: bytes,
                suggestedApp: suggested == "未知" ? nil : suggested,
                userAssignedApp: nil,
                isIgnored: false
            )
        }
    }
    
    func generateProxyConfigs() -> [ProxyConfig] {
        return [
            ProxyConfig.shadowsocks(
                id: UUID(),
                name: "香港节点 1",
                server: "hk1.example.com",
                port: 443,
                method: .aes256Gcm,
                password: "password123"
            ),
            ProxyConfig.shadowsocks(
                id: UUID(),
                name: "日本节点",
                server: "jp.example.com",
                port: 8388,
                method: .chacha20IetfPoly1305,
                password: "password456"
            ),
            ProxyConfig.shadowsocks(
                id: UUID(),
                name: "美国节点",
                server: "us.example.com",
                port: 8388,
                method: .aes128Gcm,
                password: "password789"
            ),
            ProxyConfig.socks5(
                id: UUID(),
                name: "本地 SOCKS5",
                server: "127.0.0.1",
                port: 1080,
                username: nil,
                password: nil
            )
        ]
    }
    
    func generateRules() -> [Rule] {
        return [
            Rule(
                id: UUID(),
                type: .domainSuffix("google.com"),
                action: .proxy,
                note: "Google 服务",
                isEnabled: true,
                priority: 100
            ),
            Rule(
                id: UUID(),
                type: .domainSuffix("youtube.com"),
                action: .proxy,
                note: "YouTube",
                isEnabled: true,
                priority: 99
            ),
            Rule(
                id: UUID(),
                type: .domainSuffix("twitter.com"),
                action: .proxy,
                note: "Twitter",
                isEnabled: true,
                priority: 98
            ),
            Rule(
                id: UUID(),
                type: .domainKeyword("facebook"),
                action: .proxy,
                note: "Facebook 相关",
                isEnabled: true,
                priority: 97
            ),
            Rule(
                id: UUID(),
                type: .appGroup("小红书"),
                action: .direct,
                note: "小红书直连",
                isEnabled: true,
                priority: 90
            ),
            Rule(
                id: UUID(),
                type: .appGroup("抖音"),
                action: .direct,
                note: "抖音直连",
                isEnabled: true,
                priority: 89
            ),
            Rule(
                id: UUID(),
                type: .geoip("CN"),
                action: .direct,
                note: "国内 IP 直连",
                isEnabled: true,
                priority: 50
            ),
            Rule(
                id: UUID(),
                type: .final,
                action: .proxy,
                note: "默认走代理",
                isEnabled: true,
                priority: 0
            )
        ]
    }
    
    func generateDailyTraffic() -> (proxyBytes: Int64, directBytes: Int64, upload: Int64, download: Int64) {
        let proxyDownload = Int64.random(in: 100_000_000...500_000_000)
        let proxyUpload = Int64.random(in: 10_000_000...50_000_000)
        let directDownload = Int64.random(in: 200_000_000...800_000_000)
        let directUpload = Int64.random(in: 20_000_000...80_000_000)
        
        return (
            proxyBytes: proxyDownload + proxyUpload,
            directBytes: directDownload + directUpload,
            upload: proxyUpload + directUpload,
            download: proxyDownload + directDownload
        )
    }
}

#endif
