import Foundation
import NetworkExtension
import Combine

enum VPNStatus: String {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case reasserting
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
        case .reasserting:
            return "重新连接中..."
        case .invalid:
            return "无效"
        }
    }
    
    var isConnected: Bool {
        self == .connected
    }
    
    var isTransitioning: Bool {
        self == .connecting || self == .disconnecting || self == .reasserting
    }
}

@MainActor
final class VPNManager: ObservableObject {
    static let shared = VPNManager()
    
    @Published private(set) var status: VPNStatus = .disconnected
    @Published private(set) var connectionDuration: TimeInterval = 0
    @Published private(set) var isConfigured: Bool = false
    @Published private(set) var errorMessage: String?
    
    private var tunnelManager: NETunnelProviderManager?
    private var statusObserver: AnyCancellable?
    private var configurationObserver: AnyCancellable?
    private var connectionStartTime: Date?
    private var durationTimer: Timer?
    
    private let bundleIdentifier = "com.simplerouter.PacketTunnel"
    private let tunnelDescription = "SimpleRouter"
    
    private init() {
        setupStatusObserver()
        loadConfiguration()
    }
    
    private func setupStatusObserver() {
        statusObserver = NotificationCenter.default
            .publisher(for: .NEVPNStatusDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let connection = notification.object as? NEVPNConnection else { return }
                self?.handleStatusChange(connection.status)
            }
        
        configurationObserver = NotificationCenter.default
            .publisher(for: .NEVPNConfigurationChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.loadConfiguration()
            }
    }
    
    private func handleStatusChange(_ neStatus: NEVPNStatus) {
        let previousStatus = status
        
        switch neStatus {
        case .disconnected:
            status = .disconnected
            stopDurationTimer()
        case .connecting:
            status = .connecting
        case .connected:
            status = .connected
            if previousStatus != .connected {
                startDurationTimer()
            }
        case .disconnecting:
            status = .disconnecting
        case .reasserting:
            status = .reasserting
        case .invalid:
            status = .invalid
            stopDurationTimer()
        @unknown default:
            status = .invalid
        }
        
        errorMessage = nil
    }
    
    private func startDurationTimer() {
        connectionStartTime = Date()
        connectionDuration = 0
        durationTimer?.invalidate()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, let startTime = self.connectionStartTime else { return }
                self.connectionDuration = Date().timeIntervalSince(startTime)
            }
        }
    }
    
    private func stopDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
        connectionDuration = 0
        connectionStartTime = nil
    }
    
    func loadConfiguration() {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                
                if let error = error {
                    self.errorMessage = error.localizedDescription
                    self.isConfigured = false
                    return
                }
                
                if let manager = managers?.first(where: { 
                    ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == self.bundleIdentifier
                }) ?? managers?.first {
                    self.tunnelManager = manager
                    self.isConfigured = manager.isEnabled
                    self.handleStatusChange(manager.connection.status)
                } else {
                    self.tunnelManager = nil
                    self.isConfigured = false
                }
            }
        }
    }
    
    func installConfiguration() async throws {
        let manager = NETunnelProviderManager()
        let providerProtocol = NETunnelProviderProtocol()
        
        providerProtocol.providerBundleIdentifier = bundleIdentifier
        providerProtocol.serverAddress = tunnelDescription
        
        manager.protocolConfiguration = providerProtocol
        manager.localizedDescription = tunnelDescription
        manager.isEnabled = true
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.saveToPreferences { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.loadFromPreferences { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        
        await MainActor.run {
            self.tunnelManager = manager
            self.isConfigured = true
        }
    }
    
    func removeConfiguration() async throws {
        guard let manager = tunnelManager else { return }
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.removeFromPreferences { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        
        await MainActor.run {
            self.tunnelManager = nil
            self.isConfigured = false
            self.status = .disconnected
        }
    }
    
    func startVPN() async throws {
        if tunnelManager == nil {
            try await installConfiguration()
        }
        
        guard let manager = tunnelManager else {
            throw VPNError.configurationNotFound
        }
        
        if !manager.isEnabled {
            manager.isEnabled = true
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                manager.saveToPreferences { error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
        
        do {
            try manager.connection.startVPNTunnel()
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
            }
            throw error
        }
    }
    
    func startVPN(options: [String: NSObject]?) async throws {
        if tunnelManager == nil {
            try await installConfiguration()
        }
        
        guard let manager = tunnelManager else {
            throw VPNError.configurationNotFound
        }
        
        if !manager.isEnabled {
            manager.isEnabled = true
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                manager.saveToPreferences { error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
        
        do {
            try manager.connection.startVPNTunnel(options: options)
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
            }
            throw error
        }
    }
    
    func stopVPN() {
        tunnelManager?.connection.stopVPNTunnel()
    }
    
    func toggleVPN() async throws {
        switch status {
        case .disconnected, .invalid:
            try await startVPN()
        case .connected:
            stopVPN()
        case .connecting, .disconnecting, .reasserting:
            break
        }
    }
    
    func sendMessage(_ data: Data) async throws -> Data? {
        guard let session = tunnelManager?.connection as? NETunnelProviderSession else {
            throw VPNError.sessionNotAvailable
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            do {
                try session.sendProviderMessage(data) { response in
                    continuation.resume(returning: response)
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
    
    func sendMessage(_ message: String) async throws -> String? {
        guard let data = message.data(using: .utf8) else {
            throw VPNError.invalidMessage
        }
        
        let response = try await sendMessage(data)
        return response.flatMap { String(data: $0, encoding: .utf8) }
    }
    
    func sendMessage<T: Encodable>(_ message: T) async throws -> Data? {
        let encoder = JSONEncoder()
        let data = try encoder.encode(message)
        return try await sendMessage(data)
    }
    
    func sendMessage<T: Encodable, R: Decodable>(_ message: T, responseType: R.Type) async throws -> R? {
        guard let responseData = try await sendMessage(message) else { return nil }
        let decoder = JSONDecoder()
        return try decoder.decode(R.self, from: responseData)
    }
    
    var connectionPublisher: AnyPublisher<NEVPNConnection?, Never> {
        $status
            .map { [weak self] _ in self?.tunnelManager?.connection }
            .eraseToAnyPublisher()
    }
    
    var statusPublisher: AnyPublisher<VPNStatus, Never> {
        $status.eraseToAnyPublisher()
    }
    
    func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}

enum VPNError: LocalizedError {
    case configurationNotFound
    case sessionNotAvailable
    case invalidMessage
    case connectionFailed(String)
    
    var errorDescription: String? {
        switch self {
        case .configurationNotFound:
            return "VPN配置未找到"
        case .sessionNotAvailable:
            return "VPN会话不可用"
        case .invalidMessage:
            return "无效的消息格式"
        case .connectionFailed(let reason):
            return "连接失败: \(reason)"
        }
    }
}
