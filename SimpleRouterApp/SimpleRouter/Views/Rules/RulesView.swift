import SwiftUI

struct RulesView: View {
    @State private var rules: [Rule] = []
    @State private var showingAddRule = false
    @State private var showingAppRules = false
    @State private var selectedRule: Rule?
    @State private var searchText = ""
    
    private var filteredRules: [Rule] {
        if searchText.isEmpty {
            return rules
        }
        return rules.filter { rule in
            if let value = rule.type.value {
                return value.localizedCaseInsensitiveContains(searchText)
            }
            return rule.type.displayName.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    var body: some View {
        NavigationView {
            List {
                Section {
                    NavigationLink(destination: AppRulesView()) {
                        HStack {
                            Image(systemName: "apps.iphone")
                                .foregroundColor(.blue)
                                .frame(width: 30)
                            Text("App 规则")
                            Spacer()
                            Text("\(AppMappingPresets.all.count) 个预设")
                                .foregroundColor(.secondary)
                                .font(.caption)
                        }
                    }
                } header: {
                    Text("快捷配置")
                }
                
                Section {
                    if filteredRules.isEmpty {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(.largeTitle)
                                    .foregroundColor(.secondary)
                                Text("暂无自定义规则")
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 20)
                            Spacer()
                        }
                    } else {
                        ForEach(filteredRules) { rule in
                            RuleRowView(rule: rule) {
                                selectedRule = rule
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    deleteRule(rule)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    toggleRule(rule)
                                } label: {
                                    Label(rule.isEnabled ? "禁用" : "启用",
                                          systemImage: rule.isEnabled ? "pause.circle" : "play.circle")
                                }
                                .tint(rule.isEnabled ? .orange : .green)
                            }
                        }
                        .onMove(perform: moveRules)
                    }
                } header: {
                    HStack {
                        Text("自定义规则")
                        Spacer()
                        Text("\(filteredRules.count) 条")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索规则")
            .navigationTitle("规则配置")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingAddRule = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    EditButton()
                }
            }
            .sheet(isPresented: $showingAddRule) {
                CustomRuleEditView(mode: .add) { newRule in
                    rules.append(newRule)
                    saveRules()
                }
            }
            .sheet(item: $selectedRule) { rule in
                CustomRuleEditView(mode: .edit(rule)) { updatedRule in
                    if let index = rules.firstIndex(where: { $0.id == updatedRule.id }) {
                        rules[index] = updatedRule
                        saveRules()
                    }
                }
            }
            .onAppear {
                loadRules()
            }
        }
    }
    
    private func loadRules() {
        do {
            rules = try ConfigStorage.shared.loadRules()
        } catch {
            print("Failed to load rules: \(error)")
        }
    }
    
    private func saveRules() {
        do {
            try ConfigStorage.shared.saveRules(rules)
        } catch {
            print("Failed to save rules: \(error)")
        }
    }
    
    private func deleteRule(_ rule: Rule) {
        rules.removeAll { $0.id == rule.id }
        saveRules()
    }
    
    private func toggleRule(_ rule: Rule) {
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index].isEnabled.toggle()
            saveRules()
        }
    }
    
    private func moveRules(from source: IndexSet, to destination: Int) {
        rules.move(fromOffsets: source, toOffset: destination)
        for (index, _) in rules.enumerated() {
            rules[index].priority = index
        }
        saveRules()
    }
}

struct RuleRowView: View {
    let rule: Rule
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(rule.type.displayName)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.1))
                            .foregroundColor(.blue)
                            .cornerRadius(4)
                        
                        if let value = rule.type.value {
                            Text(value)
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                    }
                    
                    if let note = rule.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
                
                ActionBadge(action: rule.action)
                
                if !rule.isEnabled {
                    Image(systemName: "pause.circle.fill")
                        .foregroundColor(.orange)
                }
            }
        }
        .buttonStyle(.plain)
        .opacity(rule.isEnabled ? 1.0 : 0.5)
    }
}

struct ActionBadge: View {
    let action: RuleAction
    
    var body: some View {
        Text(action.displayName)
            .font(.caption)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(backgroundColor)
            .foregroundColor(.white)
            .cornerRadius(6)
    }
    
    private var backgroundColor: Color {
        switch action {
        case .proxy:
            return .blue
        case .direct:
            return .green
        case .reject:
            return .red
        }
    }
}

#Preview {
    RulesView()
}
