# SimpleRouter - iOS 智能路由软件设计文档

## 1. 项目概述

### 1.1 项目背景
用户使用 VPN 服务进行科学上网，但现有工具（如 Shadowsocks）的路由规则配置复杂，无法方便地按应用程序（App）进行流量分配，导致无法精确控制哪些应用走 VPN、哪些走直连。

### 1.2 核心目标
- **按 App 路由**: 简化配置，直接选择哪些 App 走代理，哪些走直连
- **流量统计**: 实时监控每个 App 和域名消耗的流量
- **简洁易用**: 提供直观的 UI 界面，降低使用门槛

### 1.3 产品命名
**SimpleRouter** - 简单路由

---

## 2. 技术架构

### 2.1 整体架构图

```
┌─────────────────────────────────────────────────────────────┐
│                     SimpleRouter App                         │
│  ┌─────────────────┐  ┌─────────────────┐  ┌──────────────┐ │
│  │   Settings UI   │  │  Traffic Stats  │  │  Rule Config │ │
│  │   (SwiftUI)     │  │   (SwiftUI)     │  │  (SwiftUI)   │ │
│  └────────┬────────┘  └────────┬────────┘  └──────┬───────┘ │
│           │                    │                   │         │
│  ┌────────┴────────────────────┴───────────────────┴───────┐ │
│  │              Core Data / UserDefaults                    │ │
│  │           (规则存储 & 流量数据持久化)                      │ │
│  └─────────────────────────┬───────────────────────────────┘ │
│                            │ App Groups                      │
└────────────────────────────┼─────────────────────────────────┘
                             │
┌────────────────────────────┼─────────────────────────────────┐
│               PacketTunnel Extension                         │
│  ┌─────────────────────────┴───────────────────────────────┐ │
│  │              NEPacketTunnelProvider                      │ │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────────┐  │ │
│  │  │ DNS Proxy   │  │ Rule Engine │  │ Traffic Counter │  │ │
│  │  │ (DNS解析)   │  │ (规则匹配)   │  │ (流量统计)       │  │ │
│  │  └──────┬──────┘  └──────┬──────┘  └────────┬────────┘  │ │
│  │         │                │                  │            │ │
│  │  ┌──────┴────────────────┴──────────────────┴──────────┐ │ │
│  │  │              Packet Processor                        │ │ │
│  │  │           (数据包处理 & 转发)                         │ │ │
│  │  └──────────────────────┬───────────────────────────────┘ │ │
│  └─────────────────────────┼───────────────────────────────┘ │
│                            │                                 │
│  ┌─────────────────────────┴───────────────────────────────┐ │
│  │              Proxy Clients                               │ │
│  │  ┌───────────┐  ┌───────────┐  ┌───────────┐           │ │
│  │  │ SOCKS5    │  │ HTTP      │  │Shadowsocks│           │ │
│  │  └───────────┘  └───────────┘  └───────────┘           │ │
│  └─────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

### 2.2 核心组件说明

| 组件 | 说明 |
|------|------|
| **Main App** | 主应用，提供 UI 界面，管理配置和展示统计数据 |
| **PacketTunnel Extension** | Network Extension，实际处理网络流量 |
| **Rule Engine** | 规则引擎，负责判断流量走向 |
| **Traffic Counter** | 流量统计器，记录各 App/域名的流量消耗 |
| **Proxy Clients** | 代理客户端，支持多种代理协议 |

---

## 3. 核心功能设计

### 3.1 App 识别机制

#### 3.1.1 技术限制说明
⚠️ **重要**: iOS 系统限制，Network Extension **无法直接获取发起网络请求的 App 信息**。

#### 3.1.2 替代方案

**方案 A: 域名规则推断（推荐）**
- 维护常见 App 使用的域名列表
- 通过 DNS 请求的域名推断是哪个 App
- 例如: `*.xiaohongshu.com` → 小红书

**方案 B: 用户手动配置**
- 用户根据实际使用情况配置域名规则
- 提供常见 App 的预设规则模板

```swift
// App 域名映射示例
struct AppDomainMapping {
    let appName: String
    let bundleId: String  // 仅供参考
    let domains: [String] // 域名匹配规则
}

let presetMappings = [
    AppDomainMapping(
        appName: "小红书",
        bundleId: "com.xingin.discover",
        domains: ["*.xiaohongshu.com", "*.xhscdn.com", "*.xiaohongshu.net"]
    ),
    AppDomainMapping(
        appName: "抖音",
        bundleId: "com.ss.iphone.ugc.Aweme",
        domains: ["*.douyin.com", "*.douyincdn.com", "*.bytedance.com"]
    ),
    // ... 更多预设
]
```

### 3.2 规则引擎设计

#### 3.2.1 规则类型

```swift
enum RuleType {
    case domain(String)       // 域名匹配: "google.com"
    case domainSuffix(String) // 域名后缀: ".google.com" 匹配 "www.google.com"
    case domainKeyword(String)// 域名关键词: "google" 匹配包含google的域名
    case ipCidr(String)       // IP段: "192.168.0.0/16"
    case geoip(String)        // 地理位置: "CN"
    case appGroup(String)     // App分组(通过域名推断)
    case final               // 最终规则
}

enum RuleAction {
    case proxy    // 走代理
    case direct   // 直连
    case reject   // 拒绝
}

struct Rule {
    let type: RuleType
    let action: RuleAction
    let note: String?  // 规则备注
}
```

#### 3.2.2 规则匹配流程

```
                     ┌─────────────────┐
                     │   收到DNS请求    │
                     └────────┬────────┘
                              │
                     ┌────────▼────────┐
                     │  提取目标域名    │
                     └────────┬────────┘
                              │
                     ┌────────▼────────┐
              ┌──────│  遍历规则列表    │──────┐
              │      └─────────────────┘      │
              │                               │
     ┌────────▼────────┐            ┌────────▼────────┐
     │   规则匹配成功    │            │  无匹配规则      │
     └────────┬────────┘            └────────┬────────┘
              │                               │
     ┌────────▼────────┐            ┌────────▼────────┐
     │  返回规则动作    │            │ 使用Final规则   │
     │ (proxy/direct)  │            │                 │
     └─────────────────┘            └─────────────────┘
```

### 3.3 流量统计设计

#### 3.3.1 数据模型

```swift
struct TrafficRecord: Codable {
    let id: UUID
    let timestamp: Date
    let domain: String
    let appGroup: String?    // 推断的App分组
    let uploadBytes: Int64
    let downloadBytes: Int64
    let connectionCount: Int
    let ruleMatched: String  // 匹配的规则
    let action: String       // proxy/direct
}

struct TrafficSummary {
    let appGroup: String
    let totalUpload: Int64
    let totalDownload: Int64
    let proxyUpload: Int64   // 走代理的上传
    let proxyDownload: Int64 // 走代理的下载
    let directUpload: Int64  // 直连的上传
    let directDownload: Int64// 直连的下载
}
```

#### 3.3.2 统计维度

- **按 App 分组**: 小红书、抖音、微信等
- **按域名**: 具体的域名流量消耗
- **按时间**: 今日、本周、本月
- **按路由方式**: 代理流量 vs 直连流量

### 3.4 代理协议支持

#### 3.4.1 第一阶段支持
- **Shadowsocks**: 最常用的代理协议
- **SOCKS5**: 通用代理协议

#### 3.4.2 后续扩展
- VMess
- Trojan
- HTTP/HTTPS Proxy

---

## 4. 数据存储设计

### 4.1 存储方案

| 数据类型 | 存储方式 | 说明 |
|---------|---------|------|
| 代理服务器配置 | UserDefaults (App Groups) | 敏感信息，加密存储 |
| 规则配置 | JSON 文件 (App Groups) | 便于导入导出 |
| 流量统计 | SQLite / Core Data | 支持复杂查询 |
| App分组映射 | JSON 文件 | 可更新的预设列表 |

### 4.2 App Groups 共享

主 App 和 Extension 需要通过 App Groups 共享数据:

```swift
let sharedDefaults = UserDefaults(suiteName: "group.com.example.simplerouter")
let sharedContainer = FileManager.default.containerURL(
    forSecurityApplicationGroupIdentifier: "group.com.example.simplerouter"
)
```

---

## 5. UI 设计

### 5.1 主要界面

#### 5.1.1 首页 (Dashboard)
- VPN 连接状态和开关
- 今日流量概览（代理/直连）
- 实时连接数
- 快速访问常用功能

#### 5.1.2 流量统计页
- 按 App 分组的流量排行
- 饼图/柱状图展示流量分布
- 时间范围筛选（今日/本周/本月）
- 详细的域名级别流量查看

#### 5.1.3 规则配置页
- App 快速配置（预设 App 列表）
- 自定义规则编辑
- 规则导入/导出
- 规则测试功能

#### 5.1.4 服务器配置页
- Shadowsocks 服务器配置
- 服务器延迟测试
- 配置文件导入（支持 SS URI）

#### 5.1.5 设置页
- 通用设置
- DNS 设置
- 关于/帮助

### 5.2 UI 框架选择
- 使用 **SwiftUI** 构建现代化界面
- 支持 iOS 15.0+
- 支持 Dark Mode

---

## 6. 项目结构

```
SimpleRouter/
├── SimpleRouter/                    # 主 App
│   ├── App/
│   │   └── SimpleRouterApp.swift   # App入口
│   ├── Views/
│   │   ├── Dashboard/              # 首页
│   │   ├── Traffic/                # 流量统计
│   │   ├── Rules/                  # 规则配置
│   │   ├── Server/                 # 服务器配置
│   │   └── Settings/               # 设置
│   ├── ViewModels/
│   ├── Models/
│   └── Resources/
│
├── PacketTunnel/                    # Network Extension
│   ├── PacketTunnelProvider.swift  # 主入口
│   ├── Tunnel/
│   │   ├── TunnelManager.swift     # 隧道管理
│   │   └── PacketProcessor.swift   # 数据包处理
│   ├── DNS/
│   │   └── DNSProxy.swift          # DNS代理
│   ├── Proxy/
│   │   ├── ProxyProtocol.swift     # 代理协议接口
│   │   ├── ShadowsocksClient.swift # SS客户端
│   │   └── SOCKS5Client.swift      # SOCKS5客户端
│   └── Rules/
│       └── RuleEngine.swift        # 规则引擎
│
├── Shared/                          # 共享代码
│   ├── Models/
│   │   ├── ProxyConfig.swift       # 代理配置模型
│   │   ├── Rule.swift              # 规则模型
│   │   ├── TrafficRecord.swift     # 流量记录模型
│   │   └── AppMapping.swift        # App映射模型
│   ├── Storage/
│   │   ├── ConfigStorage.swift     # 配置存储
│   │   └── TrafficStorage.swift    # 流量存储
│   └── Utils/
│       ├── Logger.swift            # 日志工具
│       └── Crypto.swift            # 加密工具
│
├── SimpleRouter.xcodeproj
└── README.md
```

---

## 7. 开发计划

### Phase 1: 基础框架 (1-2周)
- [ ] 创建 Xcode 项目和 Extension Target
- [ ] 实现基础 UI 框架
- [ ] 实现 App Groups 数据共享
- [ ] 实现基本的 PacketTunnelProvider

### Phase 2: 核心功能 (2-3周)
- [ ] 实现 DNS 代理
- [ ] 实现 Shadowsocks 客户端
- [ ] 实现规则引擎
- [ ] 实现基础流量统计

### Phase 3: 完善功能 (1-2周)
- [ ] 完善 UI 界面
- [ ] 添加 App 预设规则
- [ ] 实现配置导入导出
- [ ] 添加服务器延迟测试

### Phase 4: 优化发布 (1周)
- [ ] 性能优化
- [ ] Bug 修复
- [ ] 准备 App Store 上架

---

## 8. 技术要点

### 8.1 Network Extension 注意事项
- Extension 有严格的内存限制（约 15MB）
- Extension 可能被系统随时终止
- 需要处理好断线重连
- 使用 NEPacketTunnelProvider 而非 NEAppProxyProvider

### 8.2 证书与签名
- 需要 Apple Developer 账号
- 需要配置 Network Extension 权限
- 需要配置 App Groups

### 8.3 App Store 审核
- VPN 类应用审核较严格
- 需要准备充分的隐私政策
- 建议先在 TestFlight 测试

---

## 9. 参考资源

- [Apple Network Extension Documentation](https://developer.apple.com/documentation/networkextension)
- [NEPacketTunnelProvider](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider)
- [Shadowsocks 协议](https://shadowsocks.org/doc/what-is-shadowsocks.html)

---

## 附录 A: 常见 App 域名映射预设

| App | 主要域名 |
|-----|---------|
| 小红书 | *.xiaohongshu.com, *.xhscdn.com |
| 抖音 | *.douyin.com, *.douyincdn.com |
| 微信 | *.weixin.qq.com, *.wechat.com |
| 淘宝 | *.taobao.com, *.tbcdn.cn |
| 京东 | *.jd.com, *.jdcdn.com |
| 哔哩哔哩 | *.bilibili.com, *.bilivideo.com |
| 微博 | *.weibo.com, *.sinaimg.cn |
| 知乎 | *.zhihu.com, *.zhimg.com |
| 网易云音乐 | *.163.com, *.netease.com |
| QQ | *.qq.com, *.gtimg.cn |

---

*文档版本: 1.0*
*最后更新: 2026.02.12*
