import SwiftUI

enum ServerEditMode: Identifiable {
    case add
    case edit(ProxyConfig)
    
    var id: String {
        switch self {
        case .add:
            return "add"
        case .edit(let config):
            return config.id.uuidString
        }
    }
}

@MainActor
class ServerViewModel: ObservableObject {
    @Published var servers: [ProxyConfig] = []
    @Published var selectedServerId: UUID?
    @Published var latencyResults: [UUID: Int?] = [:]
    @Published var isTestingLatency: Bool = false
    @Published var isLoading: Bool = false
    
    private let serversKey = "proxyServers"
    private let selectedServerKey = "selectedServerId"
    
    init() {
        loadServers()
    }
    
    func loadServers() {
        isLoading = true
        if let data = UserDefaults.standard.data(forKey: serversKey),
           let decoded = try? JSONDecoder().decode([ProxyConfig].self, from: data) {
            servers = decoded
        }
        if let selectedIdString = UserDefaults.standard.string(forKey: selectedServerKey),
           let selectedId = UUID(uuidString: selectedIdString) {
            selectedServerId = selectedId
        }
        isLoading = false
    }
    
    func saveServers() {
        if let encoded = try? JSONEncoder().encode(servers) {
            UserDefaults.standard.set(encoded, forKey: serversKey)
        }
        if let selectedId = selectedServerId {
            UserDefaults.standard.set(selectedId.uuidString, forKey: selectedServerKey)
        }
    }
    
    func addServer(_ config: ProxyConfig) {
        servers.append(config)
        if servers.count == 1 {
            selectedServerId = config.id
        }
        saveServers()
    }
    
    func updateServer(_ config: ProxyConfig) {
        if let index = servers.firstIndex(where: { $0.id == config.id }) {
            servers[index] = config
            saveServers()
        }
    }
    
    func deleteServer(_ config: ProxyConfig) {
        servers.removeAll { $0.id == config.id }
        if selectedServerId == config.id {
            selectedServerId = servers.first?.id
        }
        saveServers()
    }
    
    func selectServer(_ config: ProxyConfig) {
        selectedServerId = config.id
        saveServers()
    }
    
    func testLatency(for config: ProxyConfig) {
        latencyResults[config.id] = nil
        
        Task {
            let latency = await measureLatency(host: config.server, port: config.port)
            await MainActor.run {
                self.latencyResults[config.id] = latency
            }
        }
    }
    
    func testAllLatencies() {
        isTestingLatency = true
        latencyResults.removeAll()
        
        Task {
            for server in servers {
                let latency = await measureLatency(host: server.server, port: server.port)
                await MainActor.run {
                    self.latencyResults[server.id] = latency
                }
            }
            await MainActor.run {
                self.isTestingLatency = false
            }
        }
    }
    
    private func measureLatency(host: String, port: UInt16) async -> Int? {
        let startTime = Date()
        
        return await withCheckedContinuation { continuation in
            var urlComponents = URLComponents()
            urlComponents.scheme = "http"
            urlComponents.host = host
            urlComponents.port = Int(port)
            
            guard let url = urlComponents.url else {
                continuation.resume(returning: nil)
                return
            }
            
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            request.timeoutInterval = 5
            
            let task = URLSession.shared.dataTask(with: request) { _, response, error in
                if error != nil {
                    let tcpLatency = self.tcpPing(host: host, port: port)
                    continuation.resume(returning: tcpLatency)
                } else {
                    let latency = Int(Date().timeIntervalSince(startTime) * 1000)
                    continuation.resume(returning: latency)
                }
            }
            task.resume()
        }
    }
    
    private func tcpPing(host: String, port: UInt16) -> Int? {
        let startTime = Date()
        let socket = socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { return nil }
        defer { close(socket) }
        
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        inet_pton(AF_INET, host, &addr.sin_addr)
        
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        
        if result == 0 {
            return Int(Date().timeIntervalSince(startTime) * 1000)
        }
        return nil
    }
}

struct ServerView: View {
    @StateObject private var viewModel = ServerViewModel()
    @State private var editMode: ServerEditMode?
    @State private var showingDeleteConfirmation = false
    @State private var serverToDelete: ProxyConfig?
    
    var body: some View {
        NavigationView {
            Group {
                if viewModel.isLoading {
                    ProgressView()
                } else if viewModel.servers.isEmpty {
                    emptyStateView
                } else {
                    serverListView
                }
            }
            .navigationTitle("服务器")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        if !viewModel.servers.isEmpty {
                            Button {
                                viewModel.testAllLatencies()
                            } label: {
                                if viewModel.isTestingLatency {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                                } else {
                                    Image(systemName: "bolt.horizontal")
                                }
                            }
                            .disabled(viewModel.isTestingLatency)
                        }
                        
                        Button {
                            editMode = .add
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .sheet(item: $editMode) { mode in
                ServerEditView(mode: mode) { config in
                    switch mode {
                    case .add:
                        viewModel.addServer(config)
                    case .edit:
                        viewModel.updateServer(config)
                    }
                }
            }
            .alert("删除服务器", isPresented: $showingDeleteConfirmation) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    if let server = serverToDelete {
                        viewModel.deleteServer(server)
                    }
                }
            } message: {
                Text("确定要删除此服务器吗？此操作无法撤销。")
            }
        }
        .navigationViewStyle(.stack)
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "server.rack")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            
            Text("暂无服务器")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("点击右上角 + 添加服务器")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Button {
                editMode = .add
            } label: {
                Label("添加服务器", systemImage: "plus.circle.fill")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 8)
        }
        .padding()
    }
    
    private var serverListView: some View {
        List {
            ForEach(viewModel.servers) { server in
                ServerRowView(
                    server: server,
                    isSelected: viewModel.selectedServerId == server.id,
                    latency: viewModel.latencyResults[server.id] ?? nil,
                    onSelect: {
                        viewModel.selectServer(server)
                    },
                    onTestLatency: {
                        viewModel.testLatency(for: server)
                    }
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.selectServer(server)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        serverToDelete = server
                        showingDeleteConfirmation = true
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    
                    Button {
                        editMode = .edit(server)
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    .tint(.orange)
                }
            }
        }
        .listStyle(InsetGroupedListStyle())
        .refreshable {
            viewModel.loadServers()
        }
    }
}

struct ServerRowView: View {
    let server: ProxyConfig
    let isSelected: Bool
    let latency: Int?
    let onSelect: () -> Void
    let onTestLatency: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundColor(isSelected ? .green : .gray)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(server.name.isEmpty ? server.serverAddress : server.name)
                        .font(.headline)
                        .lineLimit(1)
                    
                    serverTypeTag
                }
                
                Text(server.serverAddress)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                if let remarks = server.remarks, !remarks.isEmpty {
                    Text(remarks)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            latencyView
        }
        .padding(.vertical, 4)
    }
    
    private var serverTypeTag: some View {
        Text(server.type.displayName)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                server.type == .shadowsocks
                    ? Color.purple.opacity(0.2)
                    : Color.blue.opacity(0.2)
            )
            .foregroundColor(
                server.type == .shadowsocks
                    ? .purple
                    : .blue
            )
            .cornerRadius(4)
    }
    
    @ViewBuilder
    private var latencyView: some View {
        if let latency = latency {
            Text("\(latency) ms")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(latencyColor(latency))
        } else {
            Button {
                onTestLatency()
            } label: {
                Image(systemName: "bolt.horizontal")
                    .foregroundColor(.blue)
            }
            .buttonStyle(.plain)
        }
    }
    
    private func latencyColor(_ latency: Int) -> Color {
        switch latency {
        case 0..<100:
            return .green
        case 100..<300:
            return .yellow
        case 300..<500:
            return .orange
        default:
            return .red
        }
    }
}

#Preview {
    ServerView()
}
