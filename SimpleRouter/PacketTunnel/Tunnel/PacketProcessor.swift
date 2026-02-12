import Foundation
import NetworkExtension

enum IPProtocol: UInt8 {
    case icmp = 1
    case tcp = 6
    case udp = 17
    case unknown = 255
}

enum IPVersion: UInt8 {
    case ipv4 = 4
    case ipv6 = 6
    case unknown = 0
}

struct IPHeader {
    let version: IPVersion
    let headerLength: UInt8
    let totalLength: UInt16
    let identification: UInt16
    let flags: UInt8
    let fragmentOffset: UInt16
    let ttl: UInt8
    let protocolType: IPProtocol
    let checksum: UInt16
    let sourceAddress: String
    let destinationAddress: String
    let payload: Data
}

struct TCPHeader {
    let sourcePort: UInt16
    let destinationPort: UInt16
    let sequenceNumber: UInt32
    let acknowledgmentNumber: UInt32
    let dataOffset: UInt8
    let flags: UInt8
    let windowSize: UInt16
    let checksum: UInt16
    let urgentPointer: UInt16
    let payload: Data
    
    var isSYN: Bool { flags & 0x02 != 0 }
    var isACK: Bool { flags & 0x10 != 0 }
    var isFIN: Bool { flags & 0x01 != 0 }
    var isRST: Bool { flags & 0x04 != 0 }
    var isPSH: Bool { flags & 0x08 != 0 }
}

struct UDPHeader {
    let sourcePort: UInt16
    let destinationPort: UInt16
    let length: UInt16
    let checksum: UInt16
    let payload: Data
}

struct ParsedPacket {
    let ipHeader: IPHeader
    let tcpHeader: TCPHeader?
    let udpHeader: UDPHeader?
    
    var isTCP: Bool { tcpHeader != nil }
    var isUDP: Bool { udpHeader != nil }
    
    var sourceEndpoint: String {
        if let tcp = tcpHeader {
            return "\(ipHeader.sourceAddress):\(tcp.sourcePort)"
        } else if let udp = udpHeader {
            return "\(ipHeader.sourceAddress):\(udp.sourcePort)"
        }
        return ipHeader.sourceAddress
    }
    
    var destinationEndpoint: String {
        if let tcp = tcpHeader {
            return "\(ipHeader.destinationAddress):\(tcp.destinationPort)"
        } else if let udp = udpHeader {
            return "\(ipHeader.destinationAddress):\(udp.destinationPort)"
        }
        return ipHeader.destinationAddress
    }
}

protocol PacketProcessorDelegate: AnyObject {
    func packetProcessor(_ processor: PacketProcessor, shouldProxyPacket packet: ParsedPacket) -> Bool
    func packetProcessor(_ processor: PacketProcessor, didReceiveProxyPacket packet: ParsedPacket, data: Data)
    func packetProcessor(_ processor: PacketProcessor, didReceiveDirectPacket packet: ParsedPacket, data: Data)
    func packetProcessor(_ processor: PacketProcessor, didUpdateTraffic uploadBytes: Int64, downloadBytes: Int64, forDestination: String)
}

final class PacketProcessor {
    weak var delegate: PacketProcessorDelegate?
    
    private let queue = DispatchQueue(label: "com.simplerouter.packetprocessor", qos: .userInitiated)
    private var activeConnections: [String: ConnectionInfo] = [:]
    private let connectionLock = NSLock()
    
    struct ConnectionInfo {
        let sourceEndpoint: String
        let destinationEndpoint: String
        let protocolType: IPProtocol
        let startTime: Date
        var uploadBytes: Int64
        var downloadBytes: Int64
        var lastActivityTime: Date
    }
    
    func processPackets(_ packets: [Data]) {
        queue.async { [weak self] in
            for packet in packets {
                self?.processPacket(packet)
            }
        }
    }
    
    func processPacket(_ data: Data) {
        guard let parsedPacket = parseIPPacket(data) else {
            Logger.shared.warning("Failed to parse IP packet")
            return
        }
        
        updateConnectionTracking(parsedPacket, packetSize: Int64(data.count), isUpload: true)
        
        let shouldProxy = delegate?.packetProcessor(self, shouldProxyPacket: parsedPacket) ?? false
        
        if shouldProxy {
            delegate?.packetProcessor(self, didReceiveProxyPacket: parsedPacket, data: data)
        } else {
            delegate?.packetProcessor(self, didReceiveDirectPacket: parsedPacket, data: data)
        }
    }
    
    func processIncomingPacket(_ data: Data) {
        guard let parsedPacket = parseIPPacket(data) else {
            Logger.shared.warning("Failed to parse incoming IP packet")
            return
        }
        
        updateConnectionTracking(parsedPacket, packetSize: Int64(data.count), isUpload: false)
    }
    
    func parseIPPacket(_ data: Data) -> ParsedPacket? {
        guard data.count >= 20 else { return nil }
        
        let versionAndIHL = data[0]
        let version = IPVersion(rawValue: versionAndIHL >> 4) ?? .unknown
        
        guard version == .ipv4 else {
            Logger.shared.debug("Non-IPv4 packet received, version: \(versionAndIHL >> 4)")
            return nil
        }
        
        let ihl = versionAndIHL & 0x0F
        let headerLength = UInt8(ihl * 4)
        
        guard data.count >= Int(headerLength) else { return nil }
        
        let totalLength = UInt16(data[2]) << 8 | UInt16(data[3])
        let identification = UInt16(data[4]) << 8 | UInt16(data[5])
        let flagsAndFragment = UInt16(data[6]) << 8 | UInt16(data[7])
        let flags = UInt8((flagsAndFragment >> 13) & 0x07)
        let fragmentOffset = flagsAndFragment & 0x1FFF
        let ttl = data[8]
        let protocolRaw = data[9]
        let protocolType = IPProtocol(rawValue: protocolRaw) ?? .unknown
        let checksum = UInt16(data[10]) << 8 | UInt16(data[11])
        
        let sourceAddress = "\(data[12]).\(data[13]).\(data[14]).\(data[15])"
        let destinationAddress = "\(data[16]).\(data[17]).\(data[18]).\(data[19])"
        
        let payloadStart = Int(headerLength)
        let payload = data.count > payloadStart ? data.subdata(in: payloadStart..<data.count) : Data()
        
        let ipHeader = IPHeader(
            version: version,
            headerLength: headerLength,
            totalLength: totalLength,
            identification: identification,
            flags: flags,
            fragmentOffset: fragmentOffset,
            ttl: ttl,
            protocolType: protocolType,
            checksum: checksum,
            sourceAddress: sourceAddress,
            destinationAddress: destinationAddress,
            payload: payload
        )
        
        var tcpHeader: TCPHeader?
        var udpHeader: UDPHeader?
        
        switch protocolType {
        case .tcp:
            tcpHeader = parseTCPHeader(payload)
        case .udp:
            udpHeader = parseUDPHeader(payload)
        default:
            break
        }
        
        return ParsedPacket(ipHeader: ipHeader, tcpHeader: tcpHeader, udpHeader: udpHeader)
    }
    
    private func parseTCPHeader(_ data: Data) -> TCPHeader? {
        guard data.count >= 20 else { return nil }
        
        let sourcePort = UInt16(data[0]) << 8 | UInt16(data[1])
        let destinationPort = UInt16(data[2]) << 8 | UInt16(data[3])
        let sequenceNumber = UInt32(data[4]) << 24 | UInt32(data[5]) << 16 | UInt32(data[6]) << 8 | UInt32(data[7])
        let acknowledgmentNumber = UInt32(data[8]) << 24 | UInt32(data[9]) << 16 | UInt32(data[10]) << 8 | UInt32(data[11])
        let dataOffset = (data[12] >> 4) * 4
        let flags = data[13]
        let windowSize = UInt16(data[14]) << 8 | UInt16(data[15])
        let checksum = UInt16(data[16]) << 8 | UInt16(data[17])
        let urgentPointer = UInt16(data[18]) << 8 | UInt16(data[19])
        
        let payloadStart = Int(dataOffset)
        let payload = data.count > payloadStart ? data.subdata(in: payloadStart..<data.count) : Data()
        
        return TCPHeader(
            sourcePort: sourcePort,
            destinationPort: destinationPort,
            sequenceNumber: sequenceNumber,
            acknowledgmentNumber: acknowledgmentNumber,
            dataOffset: dataOffset,
            flags: flags,
            windowSize: windowSize,
            checksum: checksum,
            urgentPointer: urgentPointer,
            payload: payload
        )
    }
    
    private func parseUDPHeader(_ data: Data) -> UDPHeader? {
        guard data.count >= 8 else { return nil }
        
        let sourcePort = UInt16(data[0]) << 8 | UInt16(data[1])
        let destinationPort = UInt16(data[2]) << 8 | UInt16(data[3])
        let length = UInt16(data[4]) << 8 | UInt16(data[5])
        let checksum = UInt16(data[6]) << 8 | UInt16(data[7])
        
        let payload = data.count > 8 ? data.subdata(in: 8..<data.count) : Data()
        
        return UDPHeader(
            sourcePort: sourcePort,
            destinationPort: destinationPort,
            length: length,
            checksum: checksum,
            payload: payload
        )
    }
    
    private func updateConnectionTracking(_ packet: ParsedPacket, packetSize: Int64, isUpload: Bool) {
        let connectionKey = generateConnectionKey(packet)
        
        connectionLock.lock()
        defer { connectionLock.unlock() }
        
        if var connection = activeConnections[connectionKey] {
            if isUpload {
                connection.uploadBytes += packetSize
            } else {
                connection.downloadBytes += packetSize
            }
            connection.lastActivityTime = Date()
            activeConnections[connectionKey] = connection
            
            delegate?.packetProcessor(
                self,
                didUpdateTraffic: connection.uploadBytes,
                downloadBytes: connection.downloadBytes,
                forDestination: packet.destinationEndpoint
            )
        } else if isUpload {
            let connection = ConnectionInfo(
                sourceEndpoint: packet.sourceEndpoint,
                destinationEndpoint: packet.destinationEndpoint,
                protocolType: packet.ipHeader.protocolType,
                startTime: Date(),
                uploadBytes: packetSize,
                downloadBytes: 0,
                lastActivityTime: Date()
            )
            activeConnections[connectionKey] = connection
        }
        
        if let tcp = packet.tcpHeader, tcp.isFIN || tcp.isRST {
            activeConnections.removeValue(forKey: connectionKey)
        }
    }
    
    private func generateConnectionKey(_ packet: ParsedPacket) -> String {
        return "\(packet.ipHeader.protocolType):\(packet.sourceEndpoint)->\(packet.destinationEndpoint)"
    }
    
    func getActiveConnections() -> [ConnectionInfo] {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        return Array(activeConnections.values)
    }
    
    func getConnectionCount() -> Int {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        return activeConnections.count
    }
    
    func cleanupStaleConnections(timeout: TimeInterval = 300) {
        connectionLock.lock()
        defer { connectionLock.unlock() }
        
        let now = Date()
        activeConnections = activeConnections.filter { _, connection in
            now.timeIntervalSince(connection.lastActivityTime) < timeout
        }
    }
    
    func extractDestinationInfo(_ data: Data) -> (address: String, port: UInt16, protocol: IPProtocol)? {
        guard let packet = parseIPPacket(data) else { return nil }
        
        var port: UInt16 = 0
        if let tcp = packet.tcpHeader {
            port = tcp.destinationPort
        } else if let udp = packet.udpHeader {
            port = udp.destinationPort
        }
        
        return (packet.ipHeader.destinationAddress, port, packet.ipHeader.protocolType)
    }
}

extension PacketProcessor {
    static func createIPv4Packet(
        sourceAddress: String,
        destinationAddress: String,
        protocolType: IPProtocol,
        payload: Data,
        ttl: UInt8 = 64
    ) -> Data? {
        let sourceComponents = sourceAddress.split(separator: ".").compactMap { UInt8($0) }
        let destComponents = destinationAddress.split(separator: ".").compactMap { UInt8($0) }
        
        guard sourceComponents.count == 4, destComponents.count == 4 else { return nil }
        
        var packet = Data()
        
        let versionAndIHL: UInt8 = 0x45
        packet.append(versionAndIHL)
        
        packet.append(0x00)
        
        let totalLength = UInt16(20 + payload.count)
        packet.append(UInt8(totalLength >> 8))
        packet.append(UInt8(totalLength & 0xFF))
        
        packet.append(contentsOf: [0x00, 0x00])
        
        packet.append(contentsOf: [0x40, 0x00])
        
        packet.append(ttl)
        
        packet.append(protocolType.rawValue)
        
        packet.append(contentsOf: [0x00, 0x00])
        
        packet.append(contentsOf: sourceComponents)
        packet.append(contentsOf: destComponents)
        
        let checksum = calculateIPChecksum(packet)
        packet[10] = UInt8(checksum >> 8)
        packet[11] = UInt8(checksum & 0xFF)
        
        packet.append(payload)
        
        return packet
    }
    
    private static func calculateIPChecksum(_ header: Data) -> UInt16 {
        var sum: UInt32 = 0
        
        for i in stride(from: 0, to: min(header.count, 20), by: 2) {
            if i == 10 {
                continue
            }
            let word = UInt32(header[i]) << 8 | UInt32(header[i + 1])
            sum += word
        }
        
        while sum >> 16 != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        
        return ~UInt16(sum & 0xFFFF)
    }
}
