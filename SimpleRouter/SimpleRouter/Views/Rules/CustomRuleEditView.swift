import SwiftUI

enum RuleEditMode: Identifiable {
    case add
    case edit(Rule)
    
    var id: String {
        switch self {
        case .add:
            return "add"
        case .edit(let rule):
            return rule.id.uuidString
        }
    }
}

struct CustomRuleEditView: View {
    @Environment(\.dismiss) private var dismiss
    
    let mode: RuleEditMode
    let onSave: (Rule) -> Void
    
    @State private var selectedTypeIndex: Int = 0
    @State private var ruleValue: String = ""
    @State private var selectedAction: RuleAction = .proxy
    @State private var note: String = ""
    @State private var isEnabled: Bool = true
    @State private var showingValidationError = false
    @State private var validationErrorMessage = ""
    
    private let ruleTypes: [(String, String)] = [
        ("DOMAIN", "域名"),
        ("DOMAIN-SUFFIX", "域名后缀"),
        ("DOMAIN-KEYWORD", "域名关键词"),
        ("IP-CIDR", "IP-CIDR"),
        ("GEOIP", "GeoIP")
    ]
    
    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }
    
    private var navigationTitle: String {
        isEditing ? "编辑规则" : "添加规则"
    }
    
    private var existingRule: Rule? {
        if case .edit(let rule) = mode { return rule }
        return nil
    }
    
    init(mode: RuleEditMode, onSave: @escaping (Rule) -> Void) {
        self.mode = mode
        self.onSave = onSave
    }
    
    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker("规则类型", selection: $selectedTypeIndex) {
                        ForEach(0..<ruleTypes.count, id: \.self) { index in
                            Text(ruleTypes[index].1).tag(index)
                        }
                    }
                    
                    TextField(placeholderText, text: $ruleValue)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("规则")
                } footer: {
                    Text(footerHint)
                        .font(.caption)
                }
                
                Section {
                    Picker("动作", selection: $selectedAction) {
                        ForEach(RuleAction.allCases, id: \.self) { action in
                            HStack {
                                Circle()
                                    .fill(actionColor(for: action))
                                    .frame(width: 10, height: 10)
                                Text(action.displayName)
                            }
                            .tag(action)
                        }
                    }
                    .pickerStyle(.inline)
                } header: {
                    Text("动作")
                }
                
                Section {
                    TextField("备注（可选）", text: $note)
                    
                    Toggle("启用规则", isOn: $isEnabled)
                } header: {
                    Text("其他")
                }
                
                if isEditing {
                    Section {
                        Button(role: .destructive) {
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("删除规则")
                                Spacer()
                            }
                        }
                    }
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
                        saveRule()
                    }
                    .fontWeight(.semibold)
                    .disabled(ruleValue.isEmpty)
                }
            }
            .alert("验证错误", isPresented: $showingValidationError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(validationErrorMessage)
            }
            .onAppear {
                loadExistingRule()
            }
        }
    }
    
    private var placeholderText: String {
        switch selectedTypeIndex {
        case 0:
            return "example.com"
        case 1:
            return ".example.com"
        case 2:
            return "example"
        case 3:
            return "192.168.1.0/24"
        case 4:
            return "CN"
        default:
            return ""
        }
    }
    
    private var footerHint: String {
        switch selectedTypeIndex {
        case 0:
            return "精确匹配指定域名"
        case 1:
            return "匹配域名及其所有子域名"
        case 2:
            return "匹配包含关键词的域名"
        case 3:
            return "匹配指定 IP 地址段，格式: IP/前缀长度"
        case 4:
            return "根据 IP 地理位置匹配，如 CN、US 等"
        default:
            return ""
        }
    }
    
    private func actionColor(for action: RuleAction) -> Color {
        switch action {
        case .proxy:
            return .blue
        case .direct:
            return .green
        case .reject:
            return .red
        }
    }
    
    private func loadExistingRule() {
        guard let rule = existingRule else { return }
        
        switch rule.type {
        case .domain(let value):
            selectedTypeIndex = 0
            ruleValue = value
        case .domainSuffix(let value):
            selectedTypeIndex = 1
            ruleValue = value
        case .domainKeyword(let value):
            selectedTypeIndex = 2
            ruleValue = value
        case .ipCidr(let value):
            selectedTypeIndex = 3
            ruleValue = value
        case .geoip(let value):
            selectedTypeIndex = 4
            ruleValue = value
        case .appGroup, .final:
            break
        }
        
        selectedAction = rule.action
        note = rule.note ?? ""
        isEnabled = rule.isEnabled
    }
    
    private func saveRule() {
        guard validateInput() else { return }
        
        let ruleType: RuleType
        switch selectedTypeIndex {
        case 0:
            ruleType = .domain(ruleValue.trimmingCharacters(in: .whitespaces))
        case 1:
            ruleType = .domainSuffix(ruleValue.trimmingCharacters(in: .whitespaces))
        case 2:
            ruleType = .domainKeyword(ruleValue.trimmingCharacters(in: .whitespaces))
        case 3:
            ruleType = .ipCidr(ruleValue.trimmingCharacters(in: .whitespaces))
        case 4:
            ruleType = .geoip(ruleValue.trimmingCharacters(in: .whitespaces).uppercased())
        default:
            return
        }
        
        let rule: Rule
        if let existing = existingRule {
            rule = Rule(
                id: existing.id,
                type: ruleType,
                action: selectedAction,
                note: note.isEmpty ? nil : note,
                isEnabled: isEnabled,
                priority: existing.priority,
                createdAt: existing.createdAt,
                updatedAt: Date()
            )
        } else {
            rule = Rule(
                type: ruleType,
                action: selectedAction,
                note: note.isEmpty ? nil : note,
                isEnabled: isEnabled
            )
        }
        
        onSave(rule)
        dismiss()
    }
    
    private func validateInput() -> Bool {
        let trimmedValue = ruleValue.trimmingCharacters(in: .whitespaces)
        
        if trimmedValue.isEmpty {
            validationErrorMessage = "请输入规则内容"
            showingValidationError = true
            return false
        }
        
        switch selectedTypeIndex {
        case 3:
            if !validateIPCIDR(trimmedValue) {
                validationErrorMessage = "请输入有效的 IP-CIDR 格式，如: 192.168.1.0/24"
                showingValidationError = true
                return false
            }
        case 4:
            if trimmedValue.count != 2 {
                validationErrorMessage = "请输入有效的国家代码，如: CN、US"
                showingValidationError = true
                return false
            }
        default:
            break
        }
        
        return true
    }
    
    private func validateIPCIDR(_ value: String) -> Bool {
        let components = value.split(separator: "/")
        guard components.count == 2 else { return false }
        
        let ipParts = components[0].split(separator: ".")
        guard ipParts.count == 4 else { return false }
        
        for part in ipParts {
            guard let octet = Int(part), octet >= 0, octet <= 255 else {
                return false
            }
        }
        
        guard let prefix = Int(components[1]), prefix >= 0, prefix <= 32 else {
            return false
        }
        
        return true
    }
}

#Preview("Add Rule") {
    CustomRuleEditView(mode: .add) { _ in }
}

#Preview("Edit Rule") {
    CustomRuleEditView(
        mode: .edit(Rule(
            type: .domainSuffix("google.com"),
            action: .proxy,
            note: "Google 服务"
        ))
    ) { _ in }
}
