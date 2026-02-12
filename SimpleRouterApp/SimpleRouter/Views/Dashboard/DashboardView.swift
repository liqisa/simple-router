import SwiftUI
import NetworkExtension

enum VPNConnectionStatus {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case invalid
    
    var description: String {
        switch self {
        case .disconnected:
            return "未连接"
        case .connecting:
            return "连接中..."
        case .connected:
            return "已连接"
        case .disconnecting:
            return "断开中..."
        case .invalid:
            return "无效"
        }
    }
    
    var color: Color {
        switch self {
        case .disconnected, .invalid:
            return .gray
        case .connecting, .disconnecting:
            return .orange
        case .connected:
            return .green
        }
    }
}

struct TrafficData {
    var todayUpload: Int64 = 0
    var todayDownload: Int64 = 0
    var proxyUpload: Int64 = 0
    var proxyDownload: Int64 = 0
    var directUpload: Int64 = 0
    var directDownload: Int64 = 0
    
    var todayTotal: Int64 {
        todayUpload + todayDownload
    }
    
    var proxyTotal: Int64 {
        proxyUpload + proxyDownload
    }
    
    var directTotal: Int64 {
        directUpload + directDownload
    }
}

@MainActor
class DashboardViewModel: ObservableObject {
    @Published var vpnStatus: VPNConnectionStatus = .disconnected
    @Published var trafficData = TrafficData()
    @Published var isLoading = false
    @Published var connectionDuration: TimeInterval = 0
    
    private var vpnManager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var connectionStartTime: Date?
    private var durationTimer: Timer?
    
    init() {
        setupVPNManager()
        loadTrafficData()
        observeVPNStatus()
    }
    
    deinit {
        if let observer = statusObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        durationTimer?.invalidate()
    }
    
    private func setupVPNManager() {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            Task { @MainActor in
                if let manager = managers?.first {
                    self?.vpnManager = manager
                    self?.updateVPNStatus(manager.connection.status)
                }
            }
        }
    }
    
    private func observeVPNStatus() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let connection = notification.object as? NEVPNConnection {
                Task { @MainActor in
                    self?.updateVPNStatus(connection.status)
                }
            }
        }
    }
    
    private func updateVPNStatus(_ status: NEVPNStatus) {
        switch status {
        case .disconnected:
            vpnStatus = .disconnected
            stopDurationTimer()
        case .connecting:
            vpnStatus = .connecting
        case .connected:
            vpnStatus = .connected
            startDurationTimer()
        case .disconnecting:
            vpnStatus = .disconnecting
        case .invalid:
            vpnStatus = .invalid
        case .reasserting:
            vpnStatus = .connecting
        @unknown default:
            vpnStatus = .invalid
        }
    }
    
    private func startDurationTimer() {
        connectionStartTime = Date()
        connectionDuration = 0
        durationTimer?.invalidate()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if let startTime = self?.connectionStartTime {
                    self?.connectionDuration = Date().timeIntervalSince(startTime)
                }
            }
        }
    }
    
    private func stopDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
        connectionDuration = 0
        connectionStartTime = nil
    }
    
    func toggleVPN() {
        guard let manager = vpnManager else {
            createAndEnableVPN()
            return
        }
        
        switch manager.connection.status {
        case .disconnected, .invalid:
            startVPN(manager)
        case .connected, .connecting:
            stopVPN(manager)
        default:
            break
        }
    }
    
    private func createAndEnableVPN() {
        let manager = NETunnelProviderManager()
        let providerProtocol = NETunnelProviderProtocol()
        providerProtocol.providerBundleIdentifier = "com.simplerouter.PacketTunnel"
        providerProtocol.serverAddress = "SimpleRouter"
        manager.protocolConfiguration = providerProtocol
        manager.localizedDescription = "SimpleRouter"
        manager.isEnabled = true
        
        manager.saveToPreferences { [weak self] error in
            if error == nil {
                manager.loadFromPreferences { _ in
                    Task { @MainActor in
                        self?.vpnManager = manager
                        self?.startVPN(manager)
                    }
                }
            }
        }
    }
    
    private func startVPN(_ manager: NETunnelProviderManager) {
        do {
            try manager.connection.startVPNTunnel()
        } catch {
            vpnStatus = .disconnected
        }
    }
    
    private func stopVPN(_ manager: NETunnelProviderManager) {
        manager.connection.stopVPNTunnel()
    }
    
    func loadTrafficData() {
        isLoading = true
        
        Task {
            #if DEBUG
            let mockData = MockDataGenerator.shared.generateDailyTraffic()
            await MainActor.run {
                self.trafficData = TrafficData(
                    todayUpload: mockData.upload,
                    todayDownload: mockData.download,
                    proxyUpload: mockData.proxyBytes / 2,
                    proxyDownload: mockData.proxyBytes / 2,
                    directUpload: mockData.directBytes / 2,
                    directDownload: mockData.directBytes / 2
                )
                self.isLoading = false
            }
            #else
            do {
                let todayTraffic = try TrafficStorage.shared.getTodayTraffic()
                let summaries = try TrafficStorage.shared.getTodaySummary()
                
                var proxyUp: Int64 = 0
                var proxyDown: Int64 = 0
                var directUp: Int64 = 0
                var directDown: Int64 = 0
                
                for summary in summaries {
                    proxyUp += summary.proxyUpload
                    proxyDown += summary.proxyDownload
                    directUp += summary.directUpload
                    directDown += summary.directDownload
                }
                
                await MainActor.run {
                    self.trafficData = TrafficData(
                        todayUpload: todayTraffic.upload,
                        todayDownload: todayTraffic.download,
                        proxyUpload: proxyUp,
                        proxyDownload: proxyDown,
                        directUpload: directUp,
                        directDownload: directDown
                    )
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                }
            }
            #endif
        }
    }
    
    func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}

struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    connectionStatusCard
                    vpnToggleCard
                    todayTrafficCard
                    trafficTypeCard
                }
                .padding()
            }
            .navigationTitle("SimpleRouter")
            .refreshable {
                viewModel.loadTrafficData()
            }
        }
    }
    
    private var connectionStatusCard: some View {
        VStack(spacing: 12) {
            HStack {
                ConnectionIndicator(status: viewModel.vpnStatus)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.vpnStatus.description)
                        .font(.headline)
                        .foregroundColor(viewModel.vpnStatus.color)
                    
                    if viewModel.vpnStatus == .connected {
                        Text("连接时长: \(viewModel.formatDuration(viewModel.connectionDuration))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
        )
    }
    
    private var vpnToggleCard: some View {
        VStack(spacing: 16) {
            Button(action: {
                viewModel.toggleVPN()
            }) {
                ZStack {
                    Circle()
                        .fill(viewModel.vpnStatus == .connected ? Color.green : Color.gray.opacity(0.3))
                        .frame(width: 120, height: 120)
                    
                    Circle()
                        .stroke(viewModel.vpnStatus.color, lineWidth: 4)
                        .frame(width: 130, height: 130)
                    
                    Image(systemName: "power")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundColor(viewModel.vpnStatus == .connected ? .white : .gray)
                }
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(viewModel.vpnStatus == .connecting || viewModel.vpnStatus == .disconnecting)
            
            Text(viewModel.vpnStatus == .connected ? "点击断开" : "点击连接")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
        )
    }
    
    private var todayTrafficCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "chart.bar.fill")
                    .foregroundColor(.blue)
                Text("今日流量")
                    .font(.headline)
                Spacer()
                Text(formatBytes(viewModel.trafficData.todayTotal))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            HStack(spacing: 20) {
                TrafficStatView(
                    title: "上传",
                    value: formatBytes(viewModel.trafficData.todayUpload),
                    icon: "arrow.up.circle.fill",
                    color: .orange
                )
                
                Divider()
                    .frame(height: 50)
                
                TrafficStatView(
                    title: "下载",
                    value: formatBytes(viewModel.trafficData.todayDownload),
                    icon: "arrow.down.circle.fill",
                    color: .blue
                )
            }
            .frame(maxWidth: .infinity)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
        )
    }
    
    private var trafficTypeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundColor(.purple)
                Text("流量分布")
                    .font(.headline)
                Spacer()
            }
            
            HStack(spacing: 16) {
                TrafficTypeView(
                    title: "代理流量",
                    upload: viewModel.trafficData.proxyUpload,
                    download: viewModel.trafficData.proxyDownload,
                    color: .green
                )
                
                TrafficTypeView(
                    title: "直连流量",
                    upload: viewModel.trafficData.directUpload,
                    download: viewModel.trafficData.directDownload,
                    color: .blue
                )
            }
            
            if viewModel.trafficData.todayTotal > 0 {
                TrafficProgressBar(
                    proxyPercentage: Double(viewModel.trafficData.proxyTotal) / Double(viewModel.trafficData.todayTotal)
                )
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
        )
    }
    
    private func formatBytes(_ bytes: Int64) -> String {
        let kb = Double(bytes) / 1024
        let mb = kb / 1024
        let gb = mb / 1024
        
        if gb >= 1 {
            return String(format: "%.2f GB", gb)
        } else if mb >= 1 {
            return String(format: "%.2f MB", mb)
        } else if kb >= 1 {
            return String(format: "%.2f KB", kb)
        } else {
            return "\(bytes) B"
        }
    }
}

struct ConnectionIndicator: View {
    let status: VPNConnectionStatus
    
    var body: some View {
        ZStack {
            Circle()
                .fill(status.color.opacity(0.2))
                .frame(width: 50, height: 50)
            
            Circle()
                .fill(status.color)
                .frame(width: 20, height: 20)
            
            if status == .connecting || status == .disconnecting {
                Circle()
                    .stroke(status.color, lineWidth: 2)
                    .frame(width: 40, height: 40)
                    .rotationEffect(.degrees(status == .connecting ? 360 : 0))
                    .animation(
                        Animation.linear(duration: 1)
                            .repeatForever(autoreverses: false),
                        value: status
                    )
            }
        }
    }
}

struct TrafficStatView: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.headline)
                    .fontWeight(.semibold)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct TrafficTypeView: View {
    let title: String
    let upload: Int64
    let download: Int64
    let color: Color
    
    private var total: Int64 {
        upload + download
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
            
            Text(formatBytes(total))
                .font(.title3)
                .fontWeight(.bold)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "arrow.up")
                        .font(.caption2)
                    Text(formatBytes(upload))
                        .font(.caption)
                }
                .foregroundColor(.secondary)
                
                HStack {
                    Image(systemName: "arrow.down")
                        .font(.caption2)
                    Text(formatBytes(download))
                        .font(.caption)
                }
                .foregroundColor(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(color.opacity(0.1))
        )
    }
    
    private func formatBytes(_ bytes: Int64) -> String {
        let kb = Double(bytes) / 1024
        let mb = kb / 1024
        let gb = mb / 1024
        
        if gb >= 1 {
            return String(format: "%.2f GB", gb)
        } else if mb >= 1 {
            return String(format: "%.2f MB", mb)
        } else if kb >= 1 {
            return String(format: "%.2f KB", kb)
        } else {
            return "\(bytes) B"
        }
    }
}

struct TrafficProgressBar: View {
    let proxyPercentage: Double
    
    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.blue.opacity(0.3))
                        .frame(height: 8)
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.green)
                        .frame(width: geometry.size.width * proxyPercentage, height: 8)
                }
            }
            .frame(height: 8)
            
            HStack {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text("代理 \(Int(proxyPercentage * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 8, height: 8)
                    Text("直连 \(Int((1 - proxyPercentage) * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}

#Preview {
    DashboardView()
}
