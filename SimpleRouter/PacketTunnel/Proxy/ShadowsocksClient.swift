import Foundation
import Network
import CommonCrypto
import CryptoKit

enum ShadowsocksMethod: String {
    case aes128Gcm = "aes-128-gcm"
    case aes256Gcm = "aes-256-gcm"
    case chacha20IetfPoly1305 = "chacha20-ietf-poly1305"
    
    var keySize: Int {
        switch self {
        case .aes128Gcm:
            return 16
        case .aes256Gcm:
            return 32
        case .chacha20IetfPoly1305:
            return 32
        }
    }
    
    var saltSize: Int {
        switch self {
        case .aes128Gcm:
            return 16
        case .aes256Gcm:
            return 32
        case .chacha20IetfPoly1305:
            return 32
        }
    }
    
    var nonceSize: Int {
        return 12
    }
    
    var tagSize: Int {
        return 16
    }
}

final class ShadowsocksClient: BaseProxyClient, ProxyClient {
    private let password: String
    private let method: ShadowsocksMethod
    private var masterKey: Data
    private var encryptorKey: Data?
    private var decryptorKey: Data?
    private var encryptorNonce: UInt64 = 0
    private var decryptorNonce: UInt64 = 0
    private var encryptorSalt: Data?
    private var decryptorSalt: Data?
    private var hasReceivedSalt = false
    private var pendingData = Data()
    private let lock = NSLock()
    
    init(host: String, port: UInt16, password: String, method: ShadowsocksMethod) {
        self.password = password
        self.method = method
        self.masterKey = ShadowsocksClient.deriveKey(password: password, keySize: method.keySize)
        super.init(host: host, port: port, queueLabel: "com.simplerouter.shadowsocks")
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
                    self.updateState(.connected)
                    self.startReceivingEncrypted()
                    callCompletion(.success(()))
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
            self?.cancelConnection()
            self?.resetCryptoState()
        }
    }
    
    func send(_ data: Data, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            guard case .connected = self.state else {
                completion(.failure(ProxyClientError.invalidState))
                return
            }
            
            do {
                let encrypted = try self.encrypt(data)
                self.connection?.send(content: encrypted, completion: .contentProcessed { error in
                    if let error = error {
                        completion(.failure(error))
                    } else {
                        completion(.success(()))
                    }
                })
            } catch {
                completion(.failure(error))
            }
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
            
            let address = ProxyAddress.from(host: host, port: port)
            var payload = address.toData()
            payload.append(data)
            
            do {
                let encrypted = try self.encrypt(payload)
                self.connection?.send(content: encrypted, completion: .contentProcessed { error in
                    if let error = error {
                        completion(.failure(error))
                    } else {
                        completion(.success(()))
                    }
                })
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    private func resetCryptoState() {
        lock.lock()
        defer { lock.unlock() }
        encryptorKey = nil
        decryptorKey = nil
        encryptorNonce = 0
        decryptorNonce = 0
        encryptorSalt = nil
        decryptorSalt = nil
        hasReceivedSalt = false
        pendingData = Data()
    }
    
    private func startReceivingEncrypted() {
        guard let connection = connection else { return }
        
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65535) { [weak self] content, _, isComplete, error in
            guard let self = self else { return }
            
            if let error = error {
                self.delegate?.proxyClient(self, didFailWithError: error)
                return
            }
            
            if let data = content, !data.isEmpty {
                self.handleReceivedData(data)
            }
            
            if !isComplete {
                self.startReceivingEncrypted()
            }
        }
    }
    
    private func handleReceivedData(_ data: Data) {
        lock.lock()
        pendingData.append(data)
        lock.unlock()
        
        processReceivedData()
    }
    
    private func processReceivedData() {
        lock.lock()
        defer { lock.unlock() }
        
        if !hasReceivedSalt {
            guard pendingData.count >= method.saltSize else { return }
            
            decryptorSalt = pendingData.prefix(method.saltSize)
            pendingData = pendingData.dropFirst(method.saltSize)
            
            if let salt = decryptorSalt {
                decryptorKey = deriveSubkey(salt: salt)
            }
            hasReceivedSalt = true
        }
        
        while pendingData.count >= 2 + method.tagSize {
            let lengthData = pendingData.prefix(2 + method.tagSize)
            
            guard let decryptedLength = try? decryptChunk(Data(lengthData)) else {
                break
            }
            
            let payloadLength = Int(UInt16(decryptedLength[0]) << 8 | UInt16(decryptedLength[1]))
            let totalLength = 2 + method.tagSize + payloadLength + method.tagSize
            
            guard pendingData.count >= totalLength else { break }
            
            let encryptedPayload = pendingData.dropFirst(2 + method.tagSize).prefix(payloadLength + method.tagSize)
            
            guard let decryptedPayload = try? decryptChunk(Data(encryptedPayload)) else {
                break
            }
            
            pendingData = pendingData.dropFirst(totalLength)
            
            delegate?.proxyClient(self, didReceiveData: decryptedPayload)
        }
    }
    
    private static func deriveKey(password: String, keySize: Int) -> Data {
        let passwordData = password.data(using: .utf8) ?? Data()
        var result = Data()
        var previous = Data()
        
        while result.count < keySize {
            var input = previous
            input.append(passwordData)
            
            var hash = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
            input.withUnsafeBytes { ptr in
                _ = CC_MD5(ptr.baseAddress, CC_LONG(input.count), &hash)
            }
            
            previous = Data(hash)
            result.append(previous)
        }
        
        return result.prefix(keySize)
    }
    
    private func deriveSubkey(salt: Data) -> Data {
        let info = "ss-subkey".data(using: .utf8)!
        return hkdfSHA1(ikm: masterKey, salt: salt, info: info, length: method.keySize)
    }
    
    private func hkdfSHA1(ikm: Data, salt: Data, info: Data, length: Int) -> Data {
        var prk = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        
        salt.withUnsafeBytes { saltPtr in
            ikm.withUnsafeBytes { ikmPtr in
                CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA1),
                       saltPtr.baseAddress, salt.count,
                       ikmPtr.baseAddress, ikm.count,
                       &prk)
            }
        }
        
        var okm = Data()
        var previous = Data()
        var counter: UInt8 = 1
        
        while okm.count < length {
            var input = previous
            input.append(info)
            input.append(counter)
            
            var output = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
            input.withUnsafeBytes { inputPtr in
                CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA1),
                       prk, prk.count,
                       inputPtr.baseAddress, input.count,
                       &output)
            }
            
            previous = Data(output)
            okm.append(previous)
            counter += 1
        }
        
        return okm.prefix(length)
    }
    
    private func encrypt(_ plaintext: Data) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        
        var result = Data()
        
        if encryptorSalt == nil {
            var salt = Data(count: method.saltSize)
            let status = salt.withUnsafeMutableBytes { ptr in
                SecRandomCopyBytes(kSecRandomDefault, method.saltSize, ptr.baseAddress!)
            }
            guard status == errSecSuccess else {
                throw ProxyClientError.encryptionFailed
            }
            encryptorSalt = salt
            encryptorKey = deriveSubkey(salt: salt)
            result.append(salt)
        }
        
        var offset = 0
        while offset < plaintext.count {
            let chunkSize = min(0x3FFF, plaintext.count - offset)
            let chunk = plaintext.subdata(in: offset..<(offset + chunkSize))
            
            var lengthData = Data([UInt8(chunkSize >> 8), UInt8(chunkSize & 0xFF)])
            let encryptedLength = try encryptChunk(lengthData)
            result.append(encryptedLength)
            
            let encryptedChunk = try encryptChunk(chunk)
            result.append(encryptedChunk)
            
            offset += chunkSize
        }
        
        return result
    }
    
    private func encryptChunk(_ plaintext: Data) throws -> Data {
        guard let key = encryptorKey else {
            throw ProxyClientError.encryptionFailed
        }
        
        var nonceData = Data(count: method.nonceSize)
        for i in 0..<8 {
            nonceData[i] = UInt8((encryptorNonce >> (i * 8)) & 0xFF)
        }
        encryptorNonce += 1
        
        switch method {
        case .aes128Gcm, .aes256Gcm:
            return try encryptAESGCM(plaintext: plaintext, key: key, nonce: nonceData)
        case .chacha20IetfPoly1305:
            return try encryptChaCha20Poly1305(plaintext: plaintext, key: key, nonce: nonceData)
        }
    }
    
    private func decryptChunk(_ ciphertext: Data) throws -> Data {
        guard let key = decryptorKey else {
            throw ProxyClientError.decryptionFailed
        }
        
        var nonceData = Data(count: method.nonceSize)
        for i in 0..<8 {
            nonceData[i] = UInt8((decryptorNonce >> (i * 8)) & 0xFF)
        }
        decryptorNonce += 1
        
        switch method {
        case .aes128Gcm, .aes256Gcm:
            return try decryptAESGCM(ciphertext: ciphertext, key: key, nonce: nonceData)
        case .chacha20IetfPoly1305:
            return try decryptChaCha20Poly1305(ciphertext: ciphertext, key: key, nonce: nonceData)
        }
    }
    
    private func encryptAESGCM(plaintext: Data, key: Data, nonce: Data) throws -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let nonceValue = try AES.GCM.Nonce(data: nonce)
        let sealedBox = try AES.GCM.seal(plaintext, using: symmetricKey, nonce: nonceValue)
        
        var result = sealedBox.ciphertext
        result.append(sealedBox.tag)
        return result
    }
    
    private func decryptAESGCM(ciphertext: Data, key: Data, nonce: Data) throws -> Data {
        guard ciphertext.count >= method.tagSize else {
            throw ProxyClientError.decryptionFailed
        }
        
        let symmetricKey = SymmetricKey(data: key)
        let nonceValue = try AES.GCM.Nonce(data: nonce)
        
        let encryptedData = ciphertext.prefix(ciphertext.count - method.tagSize)
        let tag = ciphertext.suffix(method.tagSize)
        
        let sealedBox = try AES.GCM.SealedBox(nonce: nonceValue, ciphertext: encryptedData, tag: tag)
        return try AES.GCM.open(sealedBox, using: symmetricKey)
    }
    
    private func encryptChaCha20Poly1305(plaintext: Data, key: Data, nonce: Data) throws -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let nonceValue = try ChaChaPoly.Nonce(data: nonce)
        let sealedBox = try ChaChaPoly.seal(plaintext, using: symmetricKey, nonce: nonceValue)
        
        var result = sealedBox.ciphertext
        result.append(sealedBox.tag)
        return result
    }
    
    private func decryptChaCha20Poly1305(ciphertext: Data, key: Data, nonce: Data) throws -> Data {
        guard ciphertext.count >= method.tagSize else {
            throw ProxyClientError.decryptionFailed
        }
        
        let symmetricKey = SymmetricKey(data: key)
        let nonceValue = try ChaChaPoly.Nonce(data: nonce)
        
        let encryptedData = ciphertext.prefix(ciphertext.count - method.tagSize)
        let tag = ciphertext.suffix(method.tagSize)
        
        let sealedBox = try ChaChaPoly.SealedBox(nonce: nonceValue, ciphertext: encryptedData, tag: tag)
        return try ChaChaPoly.open(sealedBox, using: symmetricKey)
    }
}
