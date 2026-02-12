# SimpleRouter

<p align="center">
  <img src="https://img.shields.io/badge/Platform-iOS%2015%2B-blue" alt="Platform">
  <img src="https://img.shields.io/badge/Swift-5.9-orange" alt="Swift">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License">
</p>

> 🚀 一款简洁易用的 iOS 智能路由软件，让你轻松管理每个 App 的网络流量

## ✨ 功能特点

### 📱 按 App 路由
- 直接选择哪些 App 走代理，哪些走直连
- 内置 25+ 常见中国 App 预设（小红书、抖音、微信、淘宝等）
- 告别复杂的域名规则配置

### 📊 流量统计
- 实时监控每个 App 的流量消耗
- 区分代理流量 vs 直连流量
- 查看域名级别的详细统计
- 支持今日/本周/本月维度

### 🔍 智能域名分析
- 自动追踪未匹配的域名
- 智能识别域名所属公司/App
- 一键生成映射规则

### 🛡️ 代理协议支持
- Shadowsocks (AEAD: aes-128-gcm, aes-256-gcm, chacha20-ietf-poly1305)
- SOCKS5 (支持用户名/密码认证)

## 📸 截图

| Dashboard | 流量统计 | 规则配置 | 服务器 |
|:---------:|:-------:|:-------:|:------:|
| 流量概览 | App排行 | 快速配置 | 节点管理 |

## 🏗️ 项目结构

```
SimpleRouter/
├── SimpleRouter/                    # 主 App
│   ├── App/                        # App 入口
│   ├── Views/                      # SwiftUI 视图
│   │   ├── Dashboard/              # 首页
│   │   ├── Traffic/                # 流量统计
│   │   ├── Rules/                  # 规则配置
│   │   ├── Server/                 # 服务器配置
│   │   └── Settings/               # 设置
│   └── ViewModels/                 # 视图模型
│
├── PacketTunnel/                    # Network Extension
│   ├── PacketTunnelProvider.swift  # 隧道提供者
│   ├── Tunnel/                     # 隧道管理
│   ├── DNS/                        # DNS 代理
│   ├── Proxy/                      # 代理客户端
│   └── Rules/                      # 规则引擎
│
└── Shared/                          # 共享代码
    ├── Models/                     # 数据模型
    ├── Storage/                    # 存储层
    ├── Utils/                      # 工具类
    └── Mock/                       # 模拟数据 (DEBUG)
```

## 🚀 快速开始

### 环境要求

- macOS 13.0+
- Xcode 15.0+
- iOS 15.0+ 设备（真机）
- Apple Developer 账号（付费，用于 Network Extension）

### 本地 UI 测试（无需付费账号）

```bash
# 1. 克隆项目
git clone https://github.com/yourname/simple-router.git
cd simple-router

# 2. 运行设置脚本
./setup_xcode_project.sh

# 3. 在 Xcode 中打开并运行
# 详见 LOCAL_TEST_GUIDE.md
```

### 完整构建

详细步骤请参考 [BUILD_GUIDE.md](./BUILD_GUIDE.md)

## 📖 文档

| 文档 | 说明 |
|------|------|
| [DESIGN.md](./DESIGN.md) | 软件架构设计文档 |
| [BUILD_GUIDE.md](./BUILD_GUIDE.md) | 构建、测试、发布指南 |
| [LOCAL_TEST_GUIDE.md](./LOCAL_TEST_GUIDE.md) | 本地 UI 测试指南 |

## 🔧 技术栈

- **UI**: SwiftUI
- **网络**: Network Framework, NetworkExtension
- **加密**: CryptoKit, CommonCrypto
- **存储**: UserDefaults, SQLite, App Groups
- **架构**: MVVM

## 📋 预设 App 映射

内置以下常见 App 的域名映射：

| 分类 | App |
|------|-----|
| 社交 | 微信、QQ、微博、知乎、小红书 |
| 视频 | 抖音、哔哩哔哩、腾讯视频、爱奇艺、优酷、快手 |
| 购物 | 淘宝、京东、拼多多、美团、饿了么 |
| 音乐 | 网易云音乐、喜马拉雅 |
| 工具 | 支付宝、高德地图、百度地图、滴滴出行、携程 |

支持自定义添加和导入/导出配置。

## 🤝 贡献

欢迎提交 Issue 和 Pull Request！

## ⚠️ 免责声明

本软件仅供学习和研究使用。使用者需自行承担使用本软件的风险和责任。请遵守当地法律法规。

## 📄 许可证

MIT License - 详见 [LICENSE](./LICENSE)

---

<p align="center">
  Made with ❤️ by SimpleRouter Team
</p>
