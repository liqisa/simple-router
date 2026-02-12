# SimpleRouter 构建、测试与发布指南

## 目录
1. [环境准备](#1-环境准备)
2. [创建 Xcode 项目](#2-创建-xcode-项目)
3. [配置证书与权限](#3-配置证书与权限)
4. [导入源代码](#4-导入源代码)
5. [本地测试](#5-本地测试)
6. [TestFlight 测试](#6-testflight-测试)
7. [App Store 发布](#7-app-store-发布)

---

## 1. 环境准备

### 1.1 开发环境要求
- **macOS**: 13.0 (Ventura) 或更高版本
- **Xcode**: 15.0 或更高版本
- **iOS 设备**: 运行 iOS 15.0 或更高版本（**必须真机测试，模拟器不支持 Network Extension**）

### 1.2 Apple Developer 账号
⚠️ **重要**: Network Extension 需要付费开发者账号

1. 访问 [Apple Developer Program](https://developer.apple.com/programs/)
2. 注册/登录开发者账号（年费 $99）
3. 在 Xcode 中登录账号：`Xcode → Settings → Accounts → +`

---

## 2. 创建 Xcode 项目

### 2.1 创建主项目

```bash
# 在 Xcode 中
1. File → New → Project
2. 选择 iOS → App
3. 配置项目:
   - Product Name: SimpleRouter
   - Team: 选择你的开发者账号
   - Organization Identifier: com.yourname (例如 com.example)
   - Interface: SwiftUI
   - Language: Swift
   - 取消勾选 "Include Tests"
4. 保存到 /Users/bytedance/workspace/code/simple-router/SimpleRouter/
```

### 2.2 添加 Network Extension Target

```bash
1. File → New → Target
2. 选择 iOS → Network Extension
3. 配置:
   - Product Name: PacketTunnel
   - Team: 同上
   - 选择 "Packet Tunnel Provider"
   - 语言: Swift
4. 点击 "Finish"
5. 当询问 "Activate scheme" 时，选择 "Cancel"
```

### 2.3 项目结构应该是

```
SimpleRouter.xcodeproj
├── SimpleRouter (主 App Target)
└── PacketTunnel (Extension Target)
```

---

## 3. 配置证书与权限

### 3.1 创建 App Group

1. 登录 [Apple Developer Portal](https://developer.apple.com/account/)
2. 进入 `Certificates, Identifiers & Profiles`
3. 选择 `Identifiers` → `App Groups` → `+`
4. 创建: `group.com.yourname.simplerouter`

### 3.2 创建 App ID

**主 App:**
1. `Identifiers` → `App IDs` → `+`
2. 选择 `App`
3. Description: `SimpleRouter`
4. Bundle ID: `com.yourname.simplerouter` (Explicit)
5. Capabilities 勾选:
   - ✅ App Groups
   - ✅ Network Extensions
6. 点击 Continue → Register

**Extension:**
1. 同样步骤创建
2. Bundle ID: `com.yourname.simplerouter.PacketTunnel`
3. Capabilities 同上

### 3.3 在 Xcode 中配置 Capabilities

**主 App Target:**
```
1. 选择项目 → SimpleRouter Target → Signing & Capabilities
2. 点击 "+ Capability" 添加:
   - App Groups: 选择 group.com.yourname.simplerouter
   - Network Extensions: 勾选 "Packet Tunnel"
   - Personal VPN
```

**PacketTunnel Target:**
```
1. 选择 PacketTunnel Target → Signing & Capabilities
2. 添加:
   - App Groups: 选择同一个 group
   - Network Extensions: 勾选 "Packet Tunnel"
```

### 3.4 修改 Constants.swift

更新 App Group ID:

```swift
// Shared/Utils/Constants.swift
struct Constants {
    struct AppGroup {
        static let identifier = "group.com.yourname.simplerouter" // 改成你的
    }
    // ...
}
```

---

## 4. 导入源代码

### 4.1 复制源文件

```bash
# 将生成的代码复制到 Xcode 项目目录

# 1. Shared 代码 (两个 Target 都需要)
将 Shared/ 目录下的文件添加到两个 Target

# 2. 主 App 代码
将 SimpleRouter/App/、Views/、ViewModels/ 添加到 SimpleRouter Target

# 3. Extension 代码  
将 PacketTunnel/ 目录下的文件添加到 PacketTunnel Target
```

### 4.2 在 Xcode 中添加文件

```
1. 右键点击项目导航中的文件夹
2. 选择 "Add Files to SimpleRouter"
3. 选择对应的 Swift 文件
4. ⚠️ 确保勾选正确的 Target Membership:
   - Shared 代码: 勾选 SimpleRouter 和 PacketTunnel
   - Views/ViewModels: 只勾选 SimpleRouter
   - PacketTunnel 代码: 只勾选 PacketTunnel
```

### 4.3 添加资源文件

```
1. 将 Resources/app_mappings.json 添加到 SimpleRouter Target
2. 确保 "Copy items if needed" 被勾选
```

### 4.4 修改 PacketTunnel Info.plist

确保 Extension 的 Info.plist 包含:

```xml
<key>NSExtension</key>
<dict>
    <key>NSExtensionPointIdentifier</key>
    <string>com.apple.networkextension.packet-tunnel</string>
    <key>NSExtensionPrincipalClass</key>
    <string>$(PRODUCT_MODULE_NAME).PacketTunnelProvider</string>
</dict>
```

---

## 5. 本地测试

### 5.1 连接真机

```
1. 用 USB 连接 iPhone 到 Mac
2. 在 iPhone 上信任电脑
3. 在 Xcode 顶部选择你的设备作为运行目标
```

### 5.2 首次运行

```
1. 选择 "SimpleRouter" Scheme
2. 点击运行 (⌘R)
3. 首次运行会提示信任开发者证书:
   iPhone → 设置 → 通用 → VPN与设备管理 → 信任
```

### 5.3 测试 VPN 连接

```
1. 打开 App
2. 配置一个代理服务器 (Settings → Server)
3. 点击连接按钮
4. 系统会弹出 "SimpleRouter 想要添加 VPN 配置" 确认框
5. 输入 iPhone 密码确认
6. VPN 图标应该出现在状态栏
```

### 5.4 测试路由规则

```
1. 添加规则让某些域名走代理，某些走直连
2. 打开 Safari 或相关 App
3. 检查流量统计页面，确认路由是否正确
```

### 5.5 调试 Extension

Network Extension 调试比较特殊:

```
1. 在 Xcode: Debug → Attach to Process by PID or Name
2. 输入 "PacketTunnel"
3. 连接 VPN 后，Extension 进程会启动
4. 此时可以查看 Extension 的日志

或使用 Console.app:
1. 打开 Mac 的 Console 应用
2. 选择你的 iPhone
3. 搜索 "SimpleRouter" 或 "PacketTunnel"
```

---

## 6. TestFlight 测试

### 6.1 准备工作

```
1. 在 App Store Connect 创建 App
   - 访问 https://appstoreconnect.apple.com
   - 我的 App → + → 新建 App
   - 填写 App 信息
```

### 6.2 创建 Archive

```
1. Xcode: Product → Scheme → SimpleRouter
2. 选择 "Any iOS Device (arm64)"
3. Product → Archive
4. 等待构建完成
```

### 6.3 上传到 TestFlight

```
1. Archive 完成后，Organizer 窗口会自动打开
2. 选择刚创建的 Archive
3. 点击 "Distribute App"
4. 选择 "App Store Connect"
5. 选择 "Upload"
6. 按提示完成上传
```

### 6.4 TestFlight 测试

```
1. 上传后等待 Apple 处理 (约 15-30 分钟)
2. 在 App Store Connect → TestFlight 中查看
3. 添加内部测试员或外部测试员
4. 测试员在 iPhone 上安装 TestFlight App
5. 通过邀请链接或邀请码安装测试版
```

---

## 7. App Store 发布

### 7.1 准备材料

| 项目 | 要求 |
|------|------|
| App 图标 | 1024x1024 px PNG |
| 截图 | 6.5" (1284x2778) 和 5.5" (1242x2208) |
| App 描述 | 简短描述和详细描述 |
| 隐私政策 | 必须提供 URL |
| 关键词 | 用于 App Store 搜索 |

### 7.2 VPN App 特别注意事项

⚠️ **VPN 类应用审核要点:**

1. **隐私政策必须详细说明:**
   - 收集哪些数据
   - 如何使用数据
   - 是否共享给第三方
   - 数据保存期限

2. **需要说明:**
   - VPN 的用途
   - 为什么需要 VPN 权限
   - 服务器位置

3. **不要提及:**
   - "翻墙"
   - "科学上网"  
   - 绕过地区限制

4. **建议的描述角度:**
   - 网络安全
   - 隐私保护
   - 流量管理

### 7.3 提交审核

```
1. 在 App Store Connect 完善 App 信息
2. 上传截图和预览视频
3. 填写审核备注 (解释 App 功能)
4. 提交审核
```

### 7.4 审核时间

- 通常: 24-48 小时
- VPN 类: 可能更长，有时需要额外审核

---

## 8. 常见问题

### Q: Extension 无法启动
```
检查:
1. App Group ID 是否一致
2. 证书和 Provisioning Profile 是否正确
3. Info.plist 中的 NSExtensionPrincipalClass 是否正确
```

### Q: VPN 连接失败
```
检查:
1. 代理服务器配置是否正确
2. 查看 Console 日志中的错误信息
3. 确保服务器可达
```

### Q: 审核被拒
```
常见原因:
1. 隐私政策不完整
2. 截图不符合要求
3. 描述中有敏感词
4. 功能描述不清晰

解决方法:
1. 仔细阅读拒绝原因
2. 修改后重新提交
3. 可以通过 Resolution Center 与审核员沟通
```

---

## 9. 快速检查清单

### 构建前检查
- [ ] Apple Developer 账号已激活
- [ ] App Group 已创建
- [ ] App ID 已创建 (主 App + Extension)
- [ ] Capabilities 已配置

### 测试前检查
- [ ] 使用真机测试（非模拟器）
- [ ] 已信任开发者证书
- [ ] 代理服务器配置正确

### 发布前检查
- [ ] App 图标已准备
- [ ] 截图已准备
- [ ] 隐私政策 URL 已准备
- [ ] App 描述已撰写
- [ ] 已在 TestFlight 充分测试

---

## 10. 参考链接

- [Apple Network Extension 文档](https://developer.apple.com/documentation/networkextension)
- [App Store Connect 帮助](https://help.apple.com/app-store-connect/)
- [App 审核指南](https://developer.apple.com/app-store/review/guidelines/)
- [TestFlight 文档](https://developer.apple.com/testflight/)

---

*文档版本: 1.0*
*最后更新: 2024*
