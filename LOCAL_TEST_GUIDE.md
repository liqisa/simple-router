# SimpleRouter 本地 UI 测试指南

> 💡 这个指南适用于没有付费 Apple Developer 账号，但想在本地测试 UI 界面的开发者

## 快速开始

### 方法一：自动创建项目（推荐）

运行项目创建脚本：

```bash
cd /Users/bytedance/workspace/code/simple-router
./setup_xcode_project.sh
```

脚本会在 `SimpleRouterApp/` 目录下创建准备好的代码结构。

### 方法二：手动创建项目

#### 1. 创建 Xcode 项目

1. 打开 Xcode
2. File → New → Project
3. 选择 **iOS → App**
4. 配置：
   - **Product Name**: SimpleRouter
   - **Team**: 选择你的个人团队（免费账号）
   - **Organization Identifier**: com.yourname
   - **Interface**: SwiftUI
   - **Language**: Swift
5. 保存位置选择 `/Users/bytedance/workspace/code/simple-router/` 目录

#### 2. 添加源文件

将以下目录拖入 Xcode 项目导航器：

| 源目录 | 目标 |
|--------|------|
| `SimpleRouter/Shared/` | 拖到项目根目录 |
| `SimpleRouter/SimpleRouter/App/` | 拖到 SimpleRouter 组 |
| `SimpleRouter/SimpleRouter/Views/` | 拖到 SimpleRouter 组 |
| `SimpleRouter/SimpleRouter/ViewModels/` | 拖到 SimpleRouter 组 |

⚠️ **重要**: 拖入时勾选：
- ✅ Copy items if needed
- ✅ Create groups
- ✅ SimpleRouter (target)

#### 3. 删除默认文件

删除 Xcode 自动生成的：
- `ContentView.swift` (我们有自己的)
- `SimpleRouterApp.swift` (如果和我们的冲突)

#### 4. 添加资源文件

将 `SimpleRouter/Shared/Resources/app_mappings.json` 添加到项目

---

## 运行测试

### 在模拟器上运行

1. 选择一个模拟器（如 iPhone 15 Pro）
2. 点击运行 (⌘R)
3. 应用会启动，显示 Mock 数据

### 测试功能

| 功能 | Mock 数据状态 |
|------|-------------|
| Dashboard | ✅ 显示模拟流量数据 |
| 流量统计 | ✅ 显示 8 个模拟应用 |
| 流量详情 | ✅ 显示模拟域名列表 |
| 未匹配域名 | ✅ 显示模拟未匹配数据 |
| 规则配置 | ✅ 显示预设规则 |
| App 规则 | ✅ 显示 25+ 预设应用 |
| 服务器配置 | ✅ 可添加/编辑 |
| 设置 | ✅ UI 可交互 |

### VPN 功能

⚠️ 由于没有 Network Extension，以下功能**无法工作**：
- 实际连接 VPN
- 真实流量统计
- 规则生效

这些功能显示的是 Mock 数据，仅用于 UI 预览。

---

## Mock 数据说明

在 `DEBUG` 模式下，应用会自动使用模拟数据：

```swift
#if DEBUG
// 使用模拟数据
let data = MockDataGenerator.shared.generateTrafficSummaries()
#else
// 使用真实数据
let data = TrafficStorage.shared.getTodaySummary()
#endif
```

### Mock 数据包含

- **流量统计**: 8 个模拟应用（小红书、抖音、微信、YouTube 等）
- **未匹配域名**: 8 个模拟未识别域名
- **服务器配置**: 4 个模拟代理服务器
- **规则列表**: 8 条模拟规则

---

## 常见问题

### Q: 为什么需要删除 ContentView.swift？

我们的项目有自己的 `ContentView.swift`，两个文件会冲突。

### Q: 编译报错 "找不到 xxx"

确保所有 Swift 文件都已添加到 SimpleRouter target。检查：
1. 选中文件
2. 右侧 File Inspector
3. Target Membership 勾选 SimpleRouter

### Q: 运行时崩溃

可能是某些依赖的文件没有添加。确保以下目录都已添加：
- Shared/Models/
- Shared/Storage/
- Shared/Utils/
- Shared/Mock/

### Q: VPN 开关没有反应

这是预期的行为。没有 Network Extension，VPN 功能不会工作。UI 会显示状态变化，但不会真正连接。

---

## 下一步

当你准备好正式开发时：

1. 注册 [Apple Developer Program](https://developer.apple.com/programs/) ($99/年)
2. 按照 [BUILD_GUIDE.md](./BUILD_GUIDE.md) 添加 Network Extension
3. 移除 Mock 数据，使用真实数据

---

## 项目结构

```
SimpleRouterApp/
├── SimpleRouter.xcodeproj
├── SimpleRouter/
│   ├── App/
│   │   └── SimpleRouterApp.swift
│   ├── Views/
│   │   ├── ContentView.swift
│   │   ├── Dashboard/
│   │   ├── Traffic/
│   │   ├── Rules/
│   │   ├── Server/
│   │   └── Settings/
│   ├── ViewModels/
│   └── Assets.xcassets/
└── Shared/
    ├── Models/
    ├── Storage/
    ├── Utils/
    ├── Mock/
    └── Resources/
```

---

*Happy Coding! 🚀*
