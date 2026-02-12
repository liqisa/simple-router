import Foundation
import Network

enum ProxyConnectionState {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case failed(Error)
}

protocol ProxyClientDelegate: AnyObject {
    func proxyClient(_ client: ProxyClient, didChangeState state: ProxyConnectionState)
    func proxyClient(_ client: ProxyClient, didReceiveData data: Data)
    func proxyClient(_ client: ProxyClient, didFailWithError error: Error)
}

protocol ProxyClient: AnyObject {
    var delegate: ProxyClientDelegate? { get set }
    var state: ProxyConnectionState { get }
    var serverHost: String { get }
    var serverPort: UInt16 { get }
    
    func connect(completion: @escaping (Result<Void, Error>) -> Void)
    func disconnect()
    func send(_ data: Data, completion: @escaping (Result<Void, Error>) -> Void)
    func sendTo(host: String, port: UInt16, data: Data, completion: @escaping (Result<Void, Error>) -> Void)
}

enum ProxyClientError: LocalizedError {
    case connectionFailed
    case disconnected
    case timeout
    case invalidState
    case invalidResponse
    case authenticationFailed
    case unsupportedMethod
    case encryptionFailed
    case decryptionFailed
    case invalidAddress
    case serverUnreachable
    case handshakeFailed
    
    var errorDescription: String? {
        switch self {
        case .connectionFailed:
            return "Failed to connect to proxy server"
        case .disconnected:
            return "Connection was disconnected"
        case .timeout:
            return "Connection timeout"
        case .invalidState:
            return "Invalid connection state"
        case .invalidResponse:
            return "Invalid response from server"
        case .authenticationFailed:
            return "Authentication failed"
        case .unsupportedMethod:
            return "Unsupported encryption method"
        case .encryptionFailed:
            return "Encryption failed"
        case .decryptionFailed:
            return "Decryption failed"
        case .invalidAddress:
            return "Invalid address"
        case .serverUnreachable:
            return "Server is unreachable"
        case .handshakeFailed:
            return "Handshake failed"
        }
    }
}

enum AddressType: UInt8 {
    case ipv4 = 0x01
    case domain = 0x03
    case ipv6 = 0x04
}

struct ProxyAddress {
    let type: AddressType
    let host: String
    let port: UInt16
    
    func toData() -> Data {
        var data = Data()
        data.append(type.rawValue)
        
        switch type {
        case .ipv4:
            let parts = host.split(separator: ".")
            for part in parts {
                if let byte = UInt8(part) {
                    data.append(byte)
                }
            }
        case .domain:
            data.append(UInt8(host.utf8.count))
            data.append(contentsOf: host.utf8)
        case .ipv6:
            let parts = host.split(separator: ":")
            for part in parts {
                if let value = UInt16(part, radix: 16) {
                    data.append(UInt8(value >> 8))
                    data.append(UInt8(value & 0xFF))
                }
            }
        }
        
        data.append(UInt8(port >> 8))
        data.append(UInt8(port & 0xFF))
        
        return data
    }
    
    static func from(host: String, port: UInt16) -> ProxyAddress {
        if host.contains(":") {
            return ProxyAddress(type: .ipv6, host: host, port: port)
        } else if host.split(separator: ".").count == 4,
                  host.split(separator: ".").allSatisfy({ UInt8($0) != nil }) {
            return ProxyAddress(type: .ipv4, host: host, port: port)
        } else {
            return ProxyAddress(type: .domain, host: host, port: port)
        }
    }
}

class BaseProxyClient {
    weak var delegate: ProxyClientDelegate?
    private(set) var state: ProxyConnectionState = .disconnected
    let serverHost: String
    let serverPort: UInt16
    var connection: NWConnection?
    let queue: DispatchQueue
    
    init(host: String, port: UInt16, queueLabel: String) {
        self.serverHost = host
        self.serverPort = port
        self.queue = DispatchQueue(label: queueLabel, qos: .userInitiated)
    }
    
    func updateState(_ newState: ProxyConnectionState) {
        state = newState
        delegate?.proxyClient(self as! ProxyClient, didChangeState: newState)
    }
    
    func createConnection(using parameters: NWParameters = .tcp) -> NWConnection {
        let host = NWEndpoint.Host(serverHost)
        let port = NWEndpoint.Port(integerLiteral: serverPort)
        return NWConnection(host: host, port: port, using: parameters)
    }
    
    func setupConnectionHandlers(completion: @escaping (Result<Void, Error>) -> Void) {
        guard let connection = connection else {
            completion(.failure(ProxyClientError.invalidState))
            return
        }
        
        connection.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.updateState(.connected)
                completion(.success(()))
            case .failed(let error):
                self.updateState(.failed(error))
                completion(.failure(error))
            case .cancelled:
                self.updateState(.disconnected)
            default:
                break
            }
        }
    }
    
    func startReceiving() {
        guard let connection = connection else { return }
        
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65535) { [weak self] content, _, isComplete, error in
            guard let self = self else { return }
            
            if let error = error {
                self.delegate?.proxyClient(self as! ProxyClient, didFailWithError: error)
                return
            }
            
            if let data = content, !data.isEmpty {
                self.delegate?.proxyClient(self as! ProxyClient, didReceiveData: data)
            }
            
            if !isComplete {
                self.startReceiving()
            }
        }
    }
    
    func cancelConnection() {
        connection?.cancel()
        connection = nil
        updateState(.disconnected)
    }
}
