import Foundation
import Network

enum SOCKS5AuthMethod: UInt8 {
    case noAuth = 0x00
    case gssapi = 0x01
    case usernamePassword = 0x02
    case noAcceptable = 0xFF
}

enum SOCKS5Command: UInt8 {
    case connect = 0x01
    case bind = 0x02
    case udpAssociate = 0x03
}

enum SOCKS5ReplyStatus: UInt8 {
    case succeeded = 0x00
    case generalFailure = 0x01
    case connectionNotAllowed = 0x02
    case networkUnreachable = 0x03
    case hostUnreachable = 0x04
    case connectionRefused = 0x05
    case ttlExpired = 0x06
    case commandNotSupported = 0x07
    case addressTypeNotSupported = 0x08
}

final class SOCKS5Client: BaseProxyClient, ProxyClient {
    private let username: String?
    private let password: String?
    private var isHandshakeComplete = false
    private var targetHost: String?
    private var targetPort: UInt16?
    private var pendingCompletion: ((Result<Void, Error>) -> Void)?
    private let lock = NSLock()
    
    init(host: String, port: UInt16, username: String? = nil, password: String? = nil) {
        self.username = username
        self.password = password
        super.init(host: host, port: port, queueLabel: "com.simplerouter.socks5")
    }
    
    var requiresAuth: Bool {
        return username != nil && password != nil
    }
    
    func connect(completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            self.updateState(.connecting)
            self.connection = self.createConnection()
            
            var completionCalled = false
            let callCompletion: (Result<Void, Error>) -> Void = { result in
                guard !completionCalled else { return }
                completionCalled = true
                completion(result)
            }
            
            self.connection?.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    self.performHandshake(completion: callCompletion)
                case .failed(let error):
                    self.updateState(.failed(error))
                    callCompletion(.failure(error))
                case .cancelled:
                    self.updateState(.disconnected)
                default:
                    break
                }
            }
            
            self.connection?.start(queue: self.queue)
        }
    }
    
    func disconnect() {
        queue.async { [weak self] in
            self?.updateState(.disconnecting)
            self?.isHandshakeComplete = false
            self?.cancelConnection()
        }
    }
    
    func send(_ data: Data, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            guard case .connected = self.state, self.isHandshakeComplete else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            self.connection?.send(content: data, completion: .contentProcessed { error in
                if let error = error {
                    completion(.failure(error))
                } else {
                    completion(.success(()))
                }
            })
        }
    }
    
    func sendTo(host: String, port: UInt16, data: Data, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            guard case .connected = self.state else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            if !self.isHandshakeComplete {
                self.targetHost = host
                self.targetPort = port
                self.lock.lock()
                self.pendingCompletion = { [weak self] result in
                    guard let self = self else { return }
                    switch result {
                    case .success:
                        self.send(data, completion: completion)
                    case .failure(let error):
                        completion(.failure(error))
                    }
                }
                self.lock.unlock()
                self.sendConnectRequest(host: host, port: port)
            } else {
                self.send(data, completion: completion)
            }
        }
    }
    
    func connectToTarget(host: String, port: UInt16, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            guard case .connected = self.state, self.isHandshakeComplete == false else {
                if self.isHandshakeComplete {
                    completion(.success(()))
                } else {
                    completion(.failure(ProxyClientError.invalidState))
                }
                return
            }
            
            self.targetHost = host
            self.targetPort = port
            self.lock.lock()
            self.pendingCompletion = completion
            self.lock.unlock()
            self.sendConnectRequest(host: host, port: port)
        }
    }
    
    private func performHandshake(completion: @escaping (Result<Void, Error>) -> Void) {
        var greeting = Data()
        greeting.append(0x05)
        
        if requiresAuth {
            greeting.append(0x02)
            greeting.append(SOCKS5AuthMethod.noAuth.rawValue)
            greeting.append(SOCKS5AuthMethod.usernamePassword.rawValue)
        } else {
            greeting.append(0x01)
            greeting.append(SOCKS5AuthMethod.noAuth.rawValue)
        }
        
        connection?.send(content: greeting, completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            
            if let error = error {
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            self.receiveGreetingResponse(completion: completion)
        })
    }
    
    private func receiveGreetingResponse(completion: @escaping (Result<Void, Error>) -> Void) {
        connection?.receive(minimumIncompleteLength: 2, maximumLength: 2) { [weak self] content, _, _, error in
            guard let self = self else { return }
            
            if let error = error {
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            guard let data = content, data.count >= 2 else {
                let error = ProxyClientError.invalidResponse
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            let version = data[0]
            let method = data[1]
            
            guard version == 0x05 else {
                let error = ProxyClientError.invalidResponse
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            if method == SOCKS5AuthMethod.noAuth.rawValue {
                self.updateState(.connected)
                completion(.success(()))
                self.startReceiving()
            } else if method == SOCKS5AuthMethod.usernamePassword.rawValue {
                self.performUsernamePasswordAuth(completion: completion)
            } else {
                let error = ProxyClientError.authenticationFailed
                self.updateState(.failed(error))
                completion(.failure(error))
            }
        }
    }
    
    private func performUsernamePasswordAuth(completion: @escaping (Result<Void, Error>) -> Void) {
        guard let username = username, let password = password else {
            let error = ProxyClientError.authenticationFailed
            updateState(.failed(error))
            completion(.failure(error))
            return
        }
        
        var authRequest = Data()
        authRequest.append(0x01)
        authRequest.append(UInt8(username.utf8.count))
        authRequest.append(contentsOf: username.utf8)
        authRequest.append(UInt8(password.utf8.count))
        authRequest.append(contentsOf: password.utf8)
        
        connection?.send(content: authRequest, completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            
            if let error = error {
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            self.receiveAuthResponse(completion: completion)
        })
    }
    
    private func receiveAuthResponse(completion: @escaping (Result<Void, Error>) -> Void) {
        connection?.receive(minimumIncompleteLength: 2, maximumLength: 2) { [weak self] content, _, _, error in
            guard let self = self else { return }
            
            if let error = error {
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            guard let data = content, data.count >= 2 else {
                let error = ProxyClientError.invalidResponse
                self.updateState(.failed(error))
                completion(.failure(error))
                return
            }
            
            let status = data[1]
            
            if status == 0x00 {
                self.updateState(.connected)
                completion(.success(()))
                self.startReceiving()
            } else {
                let error = ProxyClientError.authenticationFailed
                self.updateState(.failed(error))
                completion(.failure(error))
            }
        }
    }
    
    private func sendConnectRequest(host: String, port: UInt16) {
        var request = Data()
        request.append(0x05)
        request.append(SOCKS5Command.connect.rawValue)
        request.append(0x00)
        
        let address = ProxyAddress.from(host: host, port: port)
        request.append(address.toData())
        
        connection?.send(content: request, completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            
            if let error = error {
                self.lock.lock()
                let completion = self.pendingCompletion
                self.pendingCompletion = nil
                self.lock.unlock()
                completion?(.failure(error))
                return
            }
            
            self.receiveConnectResponse()
        })
    }
    
    private func receiveConnectResponse() {
        connection?.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] content, _, _, error in
            guard let self = self else { return }
            
            self.lock.lock()
            let completion = self.pendingCompletion
            self.pendingCompletion = nil
            self.lock.unlock()
            
            if let error = error {
                completion?(.failure(error))
                return
            }
            
            guard let data = content, data.count >= 4 else {
                completion?(.failure(ProxyClientError.invalidResponse))
                return
            }
            
            let version = data[0]
            let reply = data[1]
            let addressType = data[3]
            
            guard version == 0x05 else {
                completion?(.failure(ProxyClientError.invalidResponse))
                return
            }
            
            guard reply == SOCKS5ReplyStatus.succeeded.rawValue else {
                let error = self.errorForReplyStatus(reply)
                completion?(.failure(error))
                return
            }
            
            self.receiveRemainingAddress(addressType: addressType, completion: completion)
        }
    }
    
    private func receiveRemainingAddress(addressType: UInt8, completion: ((Result<Void, Error>) -> Void)?) {
        let bytesToRead: Int
        switch addressType {
        case AddressType.ipv4.rawValue:
            bytesToRead = 4 + 2
        case AddressType.domain.rawValue:
            connection?.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] content, _, _, error in
                guard let self = self else { return }
                
                if let error = error {
                    completion?(.failure(error))
                    return
                }
                
                guard let data = content, data.count >= 1 else {
                    completion?(.failure(ProxyClientError.invalidResponse))
                    return
                }
                
                let domainLength = Int(data[0])
                self.connection?.receive(minimumIncompleteLength: domainLength + 2, maximumLength: domainLength + 2) { [weak self] _, _, _, error in
                    guard let self = self else { return }
                    
                    if let error = error {
                        completion?(.failure(error))
                        return
                    }
                    
                    self.isHandshakeComplete = true
                    completion?(.success(()))
                }
            }
            return
        case AddressType.ipv6.rawValue:
            bytesToRead = 16 + 2
        default:
            completion?(.failure(ProxyClientError.invalidResponse))
            return
        }
        
        connection?.receive(minimumIncompleteLength: bytesToRead, maximumLength: bytesToRead) { [weak self] _, _, _, error in
            guard let self = self else { return }
            
            if let error = error {
                completion?(.failure(error))
                return
            }
            
            self.isHandshakeComplete = true
            completion?(.success(()))
        }
    }
    
    private func errorForReplyStatus(_ status: UInt8) -> Error {
        switch status {
        case SOCKS5ReplyStatus.generalFailure.rawValue:
            return ProxyClientError.connectionFailed
        case SOCKS5ReplyStatus.connectionNotAllowed.rawValue:
            return ProxyClientError.connectionFailed
        case SOCKS5ReplyStatus.networkUnreachable.rawValue:
            return ProxyClientError.serverUnreachable
        case SOCKS5ReplyStatus.hostUnreachable.rawValue:
            return ProxyClientError.serverUnreachable
        case SOCKS5ReplyStatus.connectionRefused.rawValue:
            return ProxyClientError.connectionFailed
        case SOCKS5ReplyStatus.ttlExpired.rawValue:
            return ProxyClientError.timeout
        case SOCKS5ReplyStatus.commandNotSupported.rawValue:
            return ProxyClientError.unsupportedMethod
        case SOCKS5ReplyStatus.addressTypeNotSupported.rawValue:
            return ProxyClientError.invalidAddress
        default:
            return ProxyClientError.invalidResponse
        }
    }
}
