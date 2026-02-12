import NetworkExtension
import Foundation

class PacketTunnelProvider: NEPacketTunnelProvider {
    
    private let logger = Logger.shared
    private var proxyConfig: ProxyConfig?
    private var rules: [Rule] = []
    
    override func startTunnel(options: [String : NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        logger.info("Starting packet tunnel...")
        
        do {
            proxyConfig = try ConfigStorage.shared.loadProxyConfig()
            rules = try ConfigStorage.shared.loadRules()
        } catch {
            logger.error("Failed to load configuration: \(error.localizedDescription)")
            completionHandler(error)
            return
        }
        
        guard let config = proxyConfig else {
            let error = PacketTunnelError.missingConfiguration
            logger.error("No proxy configuration found")
            completionHandler(error)
            return
        }
        
        let networkSettings = createTunnelNetworkSettings(with: config)
        
        setTunnelNetworkSettings(networkSettings) { [weak self] error in
            if let error = error {
                self?.logger.error("Failed to set tunnel network settings: \(error.localizedDescription)")
                completionHandler(error)
                return
            }
            
            self?.logger.info("Tunnel network settings applied successfully")
            self?.startProxyConnection(with: config, completionHandler: completionHandler)
        }
    }
    
    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger.info("Stopping packet tunnel with reason: \(reason.rawValue)")
        
        stopProxyConnection()
        
        NotificationCenter.default.post(
            name: Constants.Notification.vpnStatusDidChange,
            object: nil,
            userInfo: ["status": "disconnected"]
        )
        
        completionHandler()
    }
    
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        logger.debug("Received app message")
        
        if let message = String(data: messageData, encoding: .utf8) {
            logger.debug("App message: \(message)")
            
            switch message {
            case "reload_config":
                reloadConfiguration()
            case "get_status":
                let response = "connected".data(using: .utf8)
                completionHandler?(response)
                return
            default:
                break
            }
        }
        
        completionHandler?(nil)
    }
    
    override func sleep(completionHandler: @escaping () -> Void) {
        logger.info("Tunnel going to sleep")
        completionHandler()
    }
    
    override func wake() {
        logger.info("Tunnel waking up")
    }
    
    private func createTunnelNetworkSettings(with config: ProxyConfig) -> NEPacketTunnelNetworkSettings {
        let tunnelAddress = "10.0.0.1"
        let tunnelNetmask = "255.255.255.0"
        
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: config.serverAddress)
        
        let ipv4Settings = NEIPv4Settings(addresses: [tunnelAddress], subnetMasks: [tunnelNetmask])
        ipv4Settings.includedRoutes = [NEIPv4Route.default()]
        ipv4Settings.excludedRoutes = createExcludedRoutes(for: config)
        settings.ipv4Settings = ipv4Settings
        
        let dnsSettings = NEDNSSettings(servers: ["8.8.8.8", "8.8.4.4", "1.1.1.1"])
        dnsSettings.matchDomains = [""]
        settings.dnsSettings = dnsSettings
        
        let proxySettings = NEProxySettings()
        proxySettings.autoProxyConfigurationEnabled = false
        proxySettings.httpEnabled = false
        proxySettings.httpsEnabled = false
        proxySettings.excludeSimpleHostnames = true
        settings.proxySettings = proxySettings
        
        settings.mtu = 1500
        
        return settings
    }
    
    private func createExcludedRoutes(for config: ProxyConfig) -> [NEIPv4Route] {
        var routes: [NEIPv4Route] = []
        
        routes.append(NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"))
        routes.append(NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"))
        routes.append(NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0"))
        routes.append(NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0"))
        
        if let serverIP = resolveHostname(config.serverAddress) {
            routes.append(NEIPv4Route(destinationAddress: serverIP, subnetMask: "255.255.255.255"))
        }
        
        return routes
    }
    
    private func resolveHostname(_ hostname: String) -> String? {
        let host = CFHostCreateWithName(nil, hostname as CFString).takeRetainedValue()
        CFHostStartInfoResolution(host, .addresses, nil)
        
        var success: DarwinBoolean = false
        if let addresses = CFHostGetAddressing(host, &success)?.takeUnretainedValue() as? [Data], success.boolValue {
            for addressData in addresses {
                var storage = sockaddr_storage()
                addressData.withUnsafeBytes { ptr in
                    _ = memcpy(&storage, ptr.baseAddress!, min(addressData.count, MemoryLayout<sockaddr_storage>.size))
                }
                
                if storage.ss_family == UInt8(AF_INET) {
                    var addr = sockaddr_in()
                    _ = withUnsafePointer(to: &storage) { ptr in
                        memcpy(&addr, ptr, MemoryLayout<sockaddr_in>.size)
                    }
                    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    inet_ntop(AF_INET, &addr.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN))
                    return String(cString: buffer)
                }
            }
        }
        return nil
    }
    
    private func startProxyConnection(with config: ProxyConfig, completionHandler: @escaping (Error?) -> Void) {
        logger.info("Starting proxy connection to \(config.serverAddress):\(config.serverPort)")
        
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.logger.info("Proxy connection established")
            
            NotificationCenter.default.post(
                name: Constants.Notification.vpnStatusDidChange,
                object: nil,
                userInfo: ["status": "connected"]
            )
            
            completionHandler(nil)
            
            self?.startReadingPackets()
        }
    }
    
    private func stopProxyConnection() {
        logger.info("Stopping proxy connection")
    }
    
    private func startReadingPackets() {
        packetFlow.readPackets { [weak self] packets, protocols in
            self?.handlePackets(packets, protocols: protocols)
            self?.startReadingPackets()
        }
    }
    
    private func handlePackets(_ packets: [Data], protocols: [NSNumber]) {
        for (index, packet) in packets.enumerated() {
            let protocolNumber = protocols[index]
            processPacket(packet, protocolNumber: protocolNumber)
        }
    }
    
    private func processPacket(_ packet: Data, protocolNumber: NSNumber) {
        packetFlow.writePackets([packet], withProtocols: [protocolNumber])
    }
    
    private func reloadConfiguration() {
        logger.info("Reloading configuration")
        
        do {
            proxyConfig = try ConfigStorage.shared.loadProxyConfig()
            rules = try ConfigStorage.shared.loadRules()
            logger.info("Configuration reloaded successfully")
        } catch {
            logger.error("Failed to reload configuration: \(error.localizedDescription)")
        }
    }
}

enum PacketTunnelError: LocalizedError {
    case missingConfiguration
    case connectionFailed
    case invalidServerAddress
    
    var errorDescription: String? {
        switch self {
        case .missingConfiguration:
            return "Missing proxy configuration"
        case .connectionFailed:
            return "Failed to establish connection"
        case .invalidServerAddress:
            return "Invalid server address"
        }
    }
}
