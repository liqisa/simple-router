import SwiftUI
import UniformTypeIdentifiers

@MainActor
class SettingsViewModel: ObservableObject {
    @Published var autoConnect = false
    @Published var killSwitch = false
    @Published var allowLAN = true
    @Published var bypassChinaMainland = true
    
    @Published var primaryDNS = "8.8.8.8"
    @Published var secondaryDNS = "8.8.4.4"
    @Published var enableDOH = false
    @Published var dohServer = "https://dns.google/dns-query"
    
    @Published var logs: [LogEntry] = []
    @Published var isLoadingLogs = false
    
    @Published var showExportSheet = false
    @Published var showImportSheet = false
    @Published var exportData: Data?
    @Published var alertMessage = ""
    @Published var showAlert = false
    
    private let settingsKey = "appSettings"
    
    init() {
        loadSettings()
        loadLogs()
    }
    
    func loadSettings() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
            autoConnect = settings.autoConnect
            killSwitch = settings.killSwitch
            allowLAN = settings.allowLAN
            bypassChinaMainland = settings.bypassChinaMainland
            primaryDNS = settings.primaryDNS
            secondaryDNS = settings.secondaryDNS
            enableDOH = settings.enableDOH
            dohServer = settings.dohServer
        }
    }
    
    func saveSettings() {
        let settings = AppSettings(
            autoConnect: autoConnect,
            killSwitch: killSwitch,
            allowLAN: allowLAN,
            bypassChinaMainland: bypassChinaMainland,
            primaryDNS: primaryDNS,
            secondaryDNS: secondaryDNS,
            enableDOH: enableDOH,
            dohServer: dohServer
        )
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }
    
    func loadLogs() {
        isLoadingLogs = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.logs = [
                LogEntry(timestamp: Date().addingTimeInterval(-3600), level: .info, message: "VPN 连接已建立"),
                LogEntry(timestamp: Date().addingTimeInterval(-3500), level: .debug, message: "DNS 解析: google.com -> 142.250.190.14"),
                LogEntry(timestamp: Date().addingTimeInterval(-3400), level: .info, message: "代理连接: google.com:443"),
                LogEntry(timestamp: Date().addingTimeInterval(-3300), level: .warning, message: "连接超时，正在重试..."),
                LogEntry(timestamp: Date().addingTimeInterval(-3200), level: .info, message: "重试成功"),
                LogEntry(timestamp: Date().addingTimeInterval(-1800), level: .debug, message: "直连: apple.com:443"),
                LogEntry(timestamp: Date().addingTimeInterval(-900), level: .info, message: "流量统计更新"),
                LogEntry(timestamp: Date(), level: .info, message: "系统运行正常")
            ]
            self?.isLoadingLogs = false
        }
    }
    
    func clearLogs() {
        logs.removeAll()
    }
    
    func exportConfig() {
        do {
            let rulesData = try ConfigStorage.shared.exportRules()
            let settings = AppSettings(
                autoConnect: autoConnect,
                killSwitch: killSwitch,
                allowLAN: allowLAN,
                bypassChinaMainland: bypassChinaMainland,
                primaryDNS: primaryDNS,
                secondaryDNS: secondaryDNS,
                enableDOH: enableDOH,
                dohServer: dohServer
            )
            let exportConfig = ExportableConfig(
                settings: settings,
                rulesData: rulesData.base64EncodedString()
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            exportData = try encoder.encode(exportConfig)
            showExportSheet = true
        } catch {
            alertMessage = "导出失败: \(error.localizedDescription)"
            showAlert = true
        }
    }
    
    func importConfig(from data: Data) {
        do {
            let config = try JSONDecoder().decode(ExportableConfig.self, from: data)
            autoConnect = config.settings.autoConnect
            killSwitch = config.settings.killSwitch
            allowLAN = config.settings.allowLAN
            bypassChinaMainland = config.settings.bypassChinaMainland
            primaryDNS = config.settings.primaryDNS
            secondaryDNS = config.settings.secondaryDNS
            enableDOH = config.settings.enableDOH
            dohServer = config.settings.dohServer
            saveSettings()
            
            if let rulesData = Data(base64Encoded: config.rulesData) {
                try ConfigStorage.shared.importRules(from: rulesData)
            }
            
            alertMessage = "配置导入成功"
            showAlert = true
        } catch {
            alertMessage = "导入失败: \(error.localizedDescription)"
            showAlert = true
        }
    }
}

struct AppSettings: Codable {
    var autoConnect: Bool
    var killSwitch: Bool
    var allowLAN: Bool
    var bypassChinaMainland: Bool
    var primaryDNS: String
    var secondaryDNS: String
    var enableDOH: Bool
    var dohServer: String
}

struct ExportableConfig: Codable {
    var settings: AppSettings
    var rulesData: String
}

struct LogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let level: LogEntryLevel
    let message: String
    
    enum LogEntryLevel {
        case debug
        case info
        case warning
        case error
        
        var color: Color {
            switch self {
            case .debug: return .gray
            case .info: return .blue
            case .warning: return .orange
            case .error: return .red
            }
        }
        
        var icon: String {
            switch self {
            case .debug: return "magnifyingglass"
            case .info: return "info.circle"
            case .warning: return "exclamationmark.triangle"
            case .error: return "xmark.circle"
            }
        }
    }
}

struct SettingsView: View {
    @StateObject private var viewModel = SettingsViewModel()
    
    var body: some View {
        NavigationView {
            List {
                Section {
                    NavigationLink(destination: GeneralSettingsView(viewModel: viewModel)) {
                        SettingsRow(icon: "gearshape", iconColor: .gray, title: "通用设置")
                    }
                    
                    NavigationLink(destination: DNSSettingsView(viewModel: viewModel)) {
                        SettingsRow(icon: "network", iconColor: .blue, title: "DNS 设置")
                    }
                    
                    NavigationLink(destination: LogsView(viewModel: viewModel)) {
                        SettingsRow(icon: "doc.text", iconColor: .green, title: "日志查看")
                    }
                }
                
                Section {
                    NavigationLink(destination: ImportExportView(viewModel: viewModel)) {
                        SettingsRow(icon: "square.and.arrow.up.on.square", iconColor: .orange, title: "导入/导出配置")
                    }
                }
                
                Section {
                    NavigationLink(destination: AboutView()) {
                        SettingsRow(icon: "info.circle", iconColor: .purple, title: "关于")
                    }
                }
            }
            .navigationTitle("设置")
        }
        .navigationViewStyle(.stack)
        .alert(viewModel.alertMessage, isPresented: $viewModel.showAlert) {
            Button("确定", role: .cancel) {}
        }
    }
}

struct SettingsRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(iconColor)
                .cornerRadius(8)
            
            Text(title)
                .font(.body)
        }
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    
    var body: some View {
        List {
            Section(header: Text("连接")) {
                Toggle("自动连接", isOn: $viewModel.autoConnect)
                    .onChange(of: viewModel.autoConnect) { _ in
                        viewModel.saveSettings()
                    }
                
                Toggle("Kill Switch", isOn: $viewModel.killSwitch)
                    .onChange(of: viewModel.killSwitch) { _ in
                        viewModel.saveSettings()
                    }
            }
            
            Section(header: Text("网络")) {
                Toggle("允许局域网连接", isOn: $viewModel.allowLAN)
                    .onChange(of: viewModel.allowLAN) { _ in
                        viewModel.saveSettings()
                    }
                
                Toggle("绕过中国大陆", isOn: $viewModel.bypassChinaMainland)
                    .onChange(of: viewModel.bypassChinaMainland) { _ in
                        viewModel.saveSettings()
                    }
            }
        }
        .navigationTitle("通用设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DNSSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    
    var body: some View {
        List {
            Section(header: Text("DNS 服务器")) {
                HStack {
                    Text("主 DNS")
                    Spacer()
                    TextField("主 DNS", text: $viewModel.primaryDNS)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .onChange(of: viewModel.primaryDNS) { _ in
                            viewModel.saveSettings()
                        }
                }
                
                HStack {
                    Text("备用 DNS")
                    Spacer()
                    TextField("备用 DNS", text: $viewModel.secondaryDNS)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .onChange(of: viewModel.secondaryDNS) { _ in
                            viewModel.saveSettings()
                        }
                }
            }
            
            Section(header: Text("DNS over HTTPS")) {
                Toggle("启用 DoH", isOn: $viewModel.enableDOH)
                    .onChange(of: viewModel.enableDOH) { _ in
                        viewModel.saveSettings()
                    }
                
                if viewModel.enableDOH {
                    HStack {
                        Text("DoH 服务器")
                        Spacer()
                        TextField("URL", text: $viewModel.dohServer)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .onChange(of: viewModel.dohServer) { _ in
                                viewModel.saveSettings()
                            }
                    }
                }
            }
            
            Section(header: Text("预设 DNS")) {
                Button("使用 Google DNS") {
                    viewModel.primaryDNS = "8.8.8.8"
                    viewModel.secondaryDNS = "8.8.4.4"
                    viewModel.dohServer = "https://dns.google/dns-query"
                    viewModel.saveSettings()
                }
                
                Button("使用 Cloudflare DNS") {
                    viewModel.primaryDNS = "1.1.1.1"
                    viewModel.secondaryDNS = "1.0.0.1"
                    viewModel.dohServer = "https://cloudflare-dns.com/dns-query"
                    viewModel.saveSettings()
                }
                
                Button("使用阿里 DNS") {
                    viewModel.primaryDNS = "223.5.5.5"
                    viewModel.secondaryDNS = "223.6.6.6"
                    viewModel.dohServer = "https://dns.alidns.com/dns-query"
                    viewModel.saveSettings()
                }
            }
        }
        .navigationTitle("DNS 设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct LogsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var filterLevel: LogEntry.LogEntryLevel?
    
    private var filteredLogs: [LogEntry] {
        if let level = filterLevel {
            return viewModel.logs.filter { $0.level == level }
        }
        return viewModel.logs
    }
    
    var body: some View {
        VStack {
            if viewModel.isLoadingLogs {
                ProgressView("加载日志中...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.logs.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 60))
                        .foregroundColor(.gray)
                    Text("暂无日志")
                        .font(.headline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredLogs) { log in
                        LogEntryRow(entry: log)
                    }
                }
            }
        }
        .navigationTitle("日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("全部") {
                        filterLevel = nil
                    }
                    Button("调试") {
                        filterLevel = .debug
                    }
                    Button("信息") {
                        filterLevel = .info
                    }
                    Button("警告") {
                        filterLevel = .warning
                    }
                    Button("错误") {
                        filterLevel = .error
                    }
                    Divider()
                    Button("刷新") {
                        viewModel.loadLogs()
                    }
                    Button("清除日志", role: .destructive) {
                        viewModel.clearLogs()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
}

struct LogEntryRow: View {
    let entry: LogEntry
    
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.level.icon)
                .foregroundColor(entry.level.color)
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.message)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(nil)
                
                Text(dateFormatter.string(from: entry.timestamp))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct ImportExportView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var showDocumentPicker = false
    
    var body: some View {
        List {
            Section(header: Text("导出")) {
                Button(action: {
                    viewModel.exportConfig()
                }) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundColor(.blue)
                        Text("导出配置文件")
                    }
                }
            }
            
            Section(header: Text("导入")) {
                Button(action: {
                    showDocumentPicker = true
                }) {
                    HStack {
                        Image(systemName: "square.and.arrow.down")
                            .foregroundColor(.green)
                        Text("从文件导入配置")
                    }
                }
            }
            
            Section(footer: Text("配置文件包含通用设置、DNS设置和规则配置。导入配置将覆盖当前设置。")) {
                EmptyView()
            }
        }
        .navigationTitle("导入/导出")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $viewModel.showExportSheet) {
            if let data = viewModel.exportData {
                ShareSheet(items: [data])
            }
        }
        .sheet(isPresented: $showDocumentPicker) {
            DocumentPicker(contentTypes: [.json]) { url in
                if let data = try? Data(contentsOf: url) {
                    viewModel.importConfig(from: data)
                }
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct DocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL) -> Void
    
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes)
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }
    
    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        
        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }
        
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }
    }
}

struct AboutView: View {
    private let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    private let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    
    var body: some View {
        List {
            Section {
                VStack(spacing: 16) {
                    Image(systemName: "network.badge.shield.half.filled")
                        .font(.system(size: 80))
                        .foregroundColor(.blue)
                    
                    Text("SimpleRouter")
                        .font(.title)
                        .fontWeight(.bold)
                    
                    Text("版本 \(appVersion) (\(buildNumber))")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            
            Section(header: Text("应用信息")) {
                HStack {
                    Text("版本")
                    Spacer()
                    Text(appVersion)
                        .foregroundColor(.secondary)
                }
                
                HStack {
                    Text("构建号")
                    Spacer()
                    Text(buildNumber)
                        .foregroundColor(.secondary)
                }
            }
            
            Section(header: Text("开源协议")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("本应用使用以下开源组件：")
                        .font(.subheadline)
                    
                    Text("• NetworkExtension Framework")
                    Text("• SwiftUI")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.vertical, 8)
            }
            
            Section(header: Text("法律信息")) {
                NavigationLink("隐私政策") {
                    PrivacyPolicyView()
                }
                
                NavigationLink("使用条款") {
                    TermsOfServiceView()
                }
            }
            
            Section {
                VStack(spacing: 8) {
                    Text("© 2024 SimpleRouter")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text("保留所有权利")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("隐私政策")
                    .font(.title)
                    .fontWeight(.bold)
                
                Text("最后更新日期：2024年1月1日")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Group {
                    Text("数据收集")
                        .font(.headline)
                    
                    Text("SimpleRouter 不会收集、存储或传输您的任何个人数据。所有流量数据仅保存在您的本地设备上。")
                    
                    Text("网络流量")
                        .font(.headline)
                    
                    Text("本应用会处理您的网络流量以实现代理功能，但不会记录、分析或分享您的网络活动内容。")
                    
                    Text("本地存储")
                        .font(.headline)
                    
                    Text("应用配置和统计数据存储在您设备的本地存储中，您可以随时删除这些数据。")
                }
            }
            .padding()
        }
        .navigationTitle("隐私政策")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TermsOfServiceView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("使用条款")
                    .font(.title)
                    .fontWeight(.bold)
                
                Text("最后更新日期：2024年1月1日")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Group {
                    Text("服务说明")
                        .font(.headline)
                    
                    Text("SimpleRouter 是一款网络代理工具，帮助用户管理网络流量和路由规则。")
                    
                    Text("使用限制")
                        .font(.headline)
                    
                    Text("您同意不将本应用用于任何非法目的。您有责任确保您的使用符合所在地区的法律法规。")
                    
                    Text("免责声明")
                        .font(.headline)
                    
                    Text("本应用按"原样"提供，不提供任何明示或暗示的保证。开发者不对因使用本应用而产生的任何损害承担责任。")
                }
            }
            .padding()
        }
        .navigationTitle("使用条款")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    SettingsView()
}
