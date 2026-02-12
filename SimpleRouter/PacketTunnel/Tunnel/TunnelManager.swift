import Foundation
import NetworkExtension

enum TunnelState {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case disconnecting
    case error(Error)
    
    var isActive: Bool {
        switch self {
        case .connected, .reconnecting:
            return true
        default:
            return false
        }
    }
    
    var description: String {
        switch self {
        case .disconnected:
            return "Disconnected"
        case .connecting:
            return "Connecting"
        case .connected:
            return "Connected"
        case .reconnecting:
            return "Reconnecting"
        case .disconnecting:
            return "Disconnecting"
        case .error(let error):
            return "Error: \(error.localizedDescription)"
        }
    }
}

protocol TunnelManagerDelegate: AnyObject {
    func tunnelManager(_ manager: TunnelManager, didChangeState state: TunnelState)
    func tunnelManager(_ manager: TunnelManager, didReceivePackets packets: [Data])
}

final class TunnelManager {
    weak var delegate: TunnelManagerDelegate?
    
    private(set) var state: TunnelState = .disconnected {
        didSet {
            delegate?.tunnelManager(self, didChangeState: state)
            NotificationCenter.default.post(
                name: Constants.Notification.connectionStatusDidChange,
                object: self,
                userInfo: ["state": state]
            )
        }
    }
    
    private weak var packetTunnelProvider: NEPacketTunnelProvider?
    private var packetFlow: NEPacketTunnelFlow?
    private let queue = DispatchQueue(label: "com.simplerouter.tunnelmanager", qos: .userInitiated)
    private var isReadingPackets = false
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = Constants.Network.maxRetryCount
    
    init(provider: NEPacketTunnelProvider) {
        self.packetTunnelProvider = provider
        self.packetFlow = provider.packetFlow
    }
    
    func startTunnel(options: [String: Any]?, completionHandler: @escaping (Error?) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completionHandler(TunnelError.managerDeallocated)
                return
            }
            
            guard self.state != .connected && self.state != .connecting else {
                completionHandler(nil)
                return
            }
            
            self.state = .connecting
            self.reconnectAttempts = 0
            
            self.configureTunnel { error in
                if let error = error {
                    self.state = .error(error)
                    completionHandler(error)
                    return
                }
                
                self.state = .connected
                self.startReadingPackets()
                completionHandler(nil)
            }
        }
    }
    
    func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completionHandler()
                return
            }
            
            self.state = .disconnecting
            self.stopReadingPackets()
            self.state = .disconnected
            completionHandler()
        }
    }
    
    func reconnect() {
        queue.async { [weak self] in
            guard let self = self else { return }
            
            guard self.reconnectAttempts < self.maxReconnectAttempts else {
                self.state = .error(TunnelError.maxReconnectAttemptsReached)
                return
            }
            
            self.state = .reconnecting
            self.reconnectAttempts += 1
            
            let delay = Constants.Network.retryDelay * Double(self.reconnectAttempts)
            
            self.queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.startTunnel(options: nil) { _ in }
            }
        }
    }
    
    func writePackets(_ packets: [Data], protocols: [NSNumber]) {
        packetFlow?.writePackets(packets, withProtocols: protocols)
    }
    
    func writePacket(_ packet: Data, protocolNumber: NSNumber) {
        writePackets([packet], protocols: [protocolNumber])
    }
    
    private func configureTunnel(completionHandler: @escaping (Error?) -> Void) {
        guard let provider = packetTunnelProvider else {
            completionHandler(TunnelError.providerNotAvailable)
            return
        }
        
        let networkSettings = createNetworkSettings()
        
        provider.setTunnelNetworkSettings(networkSettings) { error in
            completionHandler(error)
        }
    }
    
    private func createNetworkSettings() -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.0.0.1")
        
        let ipv4Settings = NEIPv4Settings(addresses: ["10.0.0.2"], subnetMasks: ["255.255.255.0"])
        ipv4Settings.includedRoutes = [NEIPv4Route.default()]
        ipv4Settings.excludedRoutes = []
        settings.ipv4Settings = ipv4Settings
        
        let dnsSettings = NEDNSSettings(servers: ["8.8.8.8", "8.8.4.4"])
        dnsSettings.matchDomains = [""]
        settings.dnsSettings = dnsSettings
        
        settings.mtu = 1500
        
        return settings
    }
    
    private func startReadingPackets() {
        guard !isReadingPackets else { return }
        isReadingPackets = true
        readPackets()
    }
    
    private func stopReadingPackets() {
        isReadingPackets = false
    }
    
    private func readPackets() {
        guard isReadingPackets, let packetFlow = packetFlow else { return }
        
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self = self, self.isReadingPackets else { return }
            
            if !packets.isEmpty {
                self.delegate?.tunnelManager(self, didReceivePackets: packets)
            }
            
            self.queue.async { [weak self] in
                self?.readPackets()
            }
        }
    }
}

enum TunnelError: LocalizedError {
    case managerDeallocated
    case providerNotAvailable
    case maxReconnectAttemptsReached
    case invalidConfiguration
    case connectionFailed
    
    var errorDescription: String? {
        switch self {
        case .managerDeallocated:
            return "Tunnel manager was deallocated"
        case .providerNotAvailable:
            return "Packet tunnel provider is not available"
        case .maxReconnectAttemptsReached:
            return "Maximum reconnection attempts reached"
        case .invalidConfiguration:
            return "Invalid tunnel configuration"
        case .connectionFailed:
            return "Connection failed"
        }
    }
}
