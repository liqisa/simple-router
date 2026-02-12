import SwiftUI

struct ServerEditView: View {
    @Environment(\.dismiss) private var dismiss
    
    let mode: ServerEditMode
    let onSave: (ProxyConfig) -> Void
    
    @State private var name: String = ""
    @State private var serverAddress: String = ""
    @State private var port: String = ""
    @State private var selectedType: ProxyType = .shadowsocks
    @State private var remarks: String = ""
    
    @State private var ssMethod: ShadowsocksMethod = .aes256Gcm
    @State private var ssPassword: String = ""
    @State private var ssPlugin: String = ""
    @State private var ssPluginOpts: String = ""
    
    @State private var socks5Username: String = ""
    @State private var socks5Password: String = ""
    
    @State private var ssURIText: String = ""
    @State private var showingImportSheet: Bool = false
    @State private var showingImportError: Bool = false
    @State private var importErrorMessage: String = ""
    
    @State private var showingValidationError: Bool = false
    @State private var validationErrorMessage: String = ""
    
    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }
    
    private var navigationTitle: String {
        isEditing ? "编辑服务器" : "添加服务器"
    }
    
    private var existingConfig: ProxyConfig? {
        if case .edit(let config) = mode { return config }
        return nil
    }
    
    var body: some View {
        NavigationView {
            Form {
                basicInfoSection
                
                if selectedType == .shadowsocks {
                    shadowsocksSection
                    importSection
                } else {
                    socks5Section
                }
                
                remarksSection
                
                if isEditing {
                    deleteSection
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        saveConfig()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValidInput)
                }
            }
            .alert("验证错误", isPresented: $showingValidationError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(validationErrorMessage)
            }
            .alert("导入错误", isPresented: $showingImportError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(importErrorMessage)
            }
            .sheet(isPresented: $showingImportSheet) {
                importSheetView
            }
            .onAppear {
                loadExistingConfig()
            }
        }
    }
    
    private var basicInfoSection: some View {
        Section {
            TextField("名称（可选）", text: $name)
            
            TextField("服务器地址", text: $serverAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            
            TextField("端口", text: $port)
                .keyboardType(.numberPad)
            
            Picker("协议类型", selection: $selectedType) {
                ForEach(ProxyType.allCases, id: \.self) { type in
                    Text(type.displayName).tag(type)
                }
            }
        } header: {
            Text("基本信息")
        }
    }
    
    private var shadowsocksSection: some View {
        Section {
            Picker("加密方法", selection: $ssMethod) {
                ForEach(ShadowsocksMethod.allCases, id: \.self) { method in
                    Text(method.displayName).tag(method)
                }
            }
            
            SecureField("密码", text: $ssPassword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            
            TextField("插件（可选）", text: $ssPlugin)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            
            if !ssPlugin.isEmpty {
                TextField("插件选项", text: $ssPluginOpts)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("Shadowsocks 配置")
        }
    }
    
    private var socks5Section: some View {
        Section {
            TextField("用户名（可选）", text: $socks5Username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            
            SecureField("密码（可选）", text: $socks5Password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("SOCKS5 配置")
        } footer: {
            Text("如果服务器需要认证，请填写用户名和密码")
        }
    }
    
    private var importSection: some View {
        Section {
            Button {
                showingImportSheet = true
            } label: {
                HStack {
                    Image(systemName: "square.and.arrow.down")
                    Text("从 SS URI 导入")
                }
            }
        } header: {
            Text("快速导入")
        } footer: {
            Text("支持 ss:// 开头的标准 Shadowsocks URI")
        }
    }
    
    private var remarksSection: some View {
        Section {
            TextField("备注（可选）", text: $remarks)
        } header: {
            Text("备注")
        }
    }
    
    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                dismiss()
            } label: {
                HStack {
                    Spacer()
                    Text("删除服务器")
                    Spacer()
                }
            }
        }
    }
    
    private var importSheetView: some View {
        NavigationView {
            Form {
                Section {
                    TextEditor(text: $ssURIText)
                        .frame(minHeight: 100)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("SS URI")
                } footer: {
                    Text("粘贴以 ss:// 开头的链接")
                }
                
                Section {
                    Button {
                        if let config = parseSSURI(ssURIText.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            applyParsedConfig(config)
                            ssURIText = ""
                            showingImportSheet = false
                        } else {
                            importErrorMessage = "无法解析 SS URI，请检查格式是否正确"
                            showingImportError = true
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Text("导入")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(ssURIText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("导入配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        ssURIText = ""
                        showingImportSheet = false
                    }
                }
            }
        }
    }
    
    private var isValidInput: Bool {
        guard !serverAddress.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        guard let portNumber = UInt16(port), portNumber > 0 else { return false }
        
        if selectedType == .shadowsocks {
            return !ssPassword.isEmpty
        }
        
        return true
    }
    
    private func loadExistingConfig() {
        guard let config = existingConfig else { return }
        
        name = config.name
        serverAddress = config.server
        port = String(config.port)
        selectedType = config.type
        remarks = config.remarks ?? ""
        
        if let ssConfig = config.shadowsocksConfig {
            ssMethod = ssConfig.method
            ssPassword = ssConfig.password
            ssPlugin = ssConfig.plugin ?? ""
            ssPluginOpts = ssConfig.pluginOpts ?? ""
        }
        
        if let socks5Config = config.socks5Config {
            socks5Username = socks5Config.username ?? ""
            socks5Password = socks5Config.password ?? ""
        }
    }
    
    private func saveConfig() {
        guard validateInput() else { return }
        
        let portNumber = UInt16(port) ?? 0
        var config: ProxyConfig
        
        if selectedType == .shadowsocks {
            config = ProxyConfig.shadowsocks(
                name: name.trimmingCharacters(in: .whitespaces),
                server: serverAddress.trimmingCharacters(in: .whitespaces),
                port: portNumber,
                method: ssMethod,
                password: ssPassword,
                plugin: ssPlugin.isEmpty ? nil : ssPlugin,
                pluginOpts: ssPluginOpts.isEmpty ? nil : ssPluginOpts,
                remarks: remarks.isEmpty ? nil : remarks
            )
        } else {
            config = ProxyConfig.socks5(
                name: name.trimmingCharacters(in: .whitespaces),
                server: serverAddress.trimmingCharacters(in: .whitespaces),
                port: portNumber,
                username: socks5Username.isEmpty ? nil : socks5Username,
                password: socks5Password.isEmpty ? nil : socks5Password,
                remarks: remarks.isEmpty ? nil : remarks
            )
        }
        
        if let existing = existingConfig {
            config.id = existing.id
            config.createdAt = existing.createdAt
            config.updatedAt = Date()
        }
        
        onSave(config)
        dismiss()
    }
    
    private func validateInput() -> Bool {
        let trimmedAddress = serverAddress.trimmingCharacters(in: .whitespaces)
        
        if trimmedAddress.isEmpty {
            validationErrorMessage = "请输入服务器地址"
            showingValidationError = true
            return false
        }
        
        guard let portNumber = UInt16(port), portNumber > 0 else {
            validationErrorMessage = "请输入有效的端口号 (1-65535)"
            showingValidationError = true
            return false
        }
        
        if selectedType == .shadowsocks && ssPassword.isEmpty {
            validationErrorMessage = "请输入 Shadowsocks 密码"
            showingValidationError = true
            return false
        }
        
        return true
    }
    
    private func parseSSURI(_ uri: String) -> ParsedSSConfig? {
        guard uri.hasPrefix("ss://") else { return nil }
        
        var workingURI = String(uri.dropFirst(5))
        
        var tag: String?
        if let hashIndex = workingURI.lastIndex(of: "#") {
            let tagPart = String(workingURI[workingURI.index(after: hashIndex)...])
            tag = tagPart.removingPercentEncoding ?? tagPart
            workingURI = String(workingURI[..<hashIndex])
        }
        
        if let atIndex = workingURI.firstIndex(of: "@") {
            let base64Part = String(workingURI[..<atIndex])
            let serverPart = String(workingURI[workingURI.index(after: atIndex)...])
            
            guard let decodedData = decodeBase64(base64Part),
                  let decoded = String(data: decodedData, encoding: .utf8),
                  let colonIndex = decoded.firstIndex(of: ":") else {
                return nil
            }
            
            let method = String(decoded[..<colonIndex])
            let password = String(decoded[decoded.index(after: colonIndex)...])
            
            guard let (host, port) = parseHostPort(serverPart) else { return nil }
            
            return ParsedSSConfig(
                server: host,
                port: port,
                method: method,
                password: password,
                tag: tag
            )
        } else {
            guard let decodedData = decodeBase64(workingURI),
                  let decoded = String(data: decodedData, encoding: .utf8) else {
                return nil
            }
            
            let parts = decoded.components(separatedBy: "@")
            guard parts.count == 2 else { return nil }
            
            let methodPassword = parts[0]
            guard let colonIndex = methodPassword.firstIndex(of: ":") else { return nil }
            
            let method = String(methodPassword[..<colonIndex])
            let password = String(methodPassword[methodPassword.index(after: colonIndex)...])
            
            guard let (host, port) = parseHostPort(parts[1]) else { return nil }
            
            return ParsedSSConfig(
                server: host,
                port: port,
                method: method,
                password: password,
                tag: tag
            )
        }
    }
    
    private func decodeBase64(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        
        let padding = base64.count % 4
        if padding > 0 {
            base64 += String(repeating: "=", count: 4 - padding)
        }
        
        return Data(base64Encoded: base64)
    }
    
    private func parseHostPort(_ string: String) -> (String, UInt16)? {
        var hostPortString = string
        
        if let queryIndex = hostPortString.firstIndex(of: "?") {
            hostPortString = String(hostPortString[..<queryIndex])
        }
        if let slashIndex = hostPortString.firstIndex(of: "/") {
            hostPortString = String(hostPortString[..<slashIndex])
        }
        
        guard let colonIndex = hostPortString.lastIndex(of: ":") else { return nil }
        
        let host = String(hostPortString[..<colonIndex])
        let portString = String(hostPortString[hostPortString.index(after: colonIndex)...])
        
        guard let port = UInt16(portString) else { return nil }
        
        return (host, port)
    }
    
    private func applyParsedConfig(_ config: ParsedSSConfig) {
        serverAddress = config.server
        port = String(config.port)
        ssPassword = config.password
        
        if let method = ShadowsocksMethod.allCases.first(where: { $0.rawValue == config.method.lowercased() }) {
            ssMethod = method
        }
        
        if let tag = config.tag, !tag.isEmpty {
            name = tag
        }
        
        selectedType = .shadowsocks
    }
}

private struct ParsedSSConfig {
    let server: String
    let port: UInt16
    let method: String
    let password: String
    let tag: String?
}

#Preview("Add Server") {
    ServerEditView(mode: .add) { _ in }
}

#Preview("Edit Server") {
    ServerEditView(
        mode: .edit(ProxyConfig.shadowsocks(
            name: "My Server",
            server: "example.com",
            port: 8388,
            method: .aes256Gcm,
            password: "password123",
            remarks: "Test server"
        ))
    ) { _ in }
}
