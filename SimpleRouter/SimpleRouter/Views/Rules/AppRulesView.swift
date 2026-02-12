import SwiftUI

struct AppRulesView: View {
    @State private var appMappings: [AppDomainMapping] = AppMappingPresets.all
    @State private var selectedCategory: AppCategory? = nil
    @State private var searchText = ""
    
    private var categories: [AppCategory] {
        Array(Set(appMappings.map { $0.category })).sorted { $0.displayName < $1.displayName }
    }
    
    private var filteredApps: [AppDomainMapping] {
        var result = appMappings
        
        if let category = selectedCategory {
            result = result.filter { $0.category == category }
        }
        
        if !searchText.isEmpty {
            result = result.filter { $0.appName.localizedCaseInsensitiveContains(searchText) }
        }
        
        return result
    }
    
    private var groupedApps: [(AppCategory, [AppDomainMapping])] {
        let grouped = Dictionary(grouping: filteredApps) { $0.category }
        return grouped.sorted { $0.key.displayName < $1.key.displayName }
    }
    
    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        CategoryChip(
                            title: "全部",
                            isSelected: selectedCategory == nil
                        ) {
                            selectedCategory = nil
                        }
                        
                        ForEach(categories, id: \.self) { category in
                            CategoryChip(
                                title: category.displayName,
                                isSelected: selectedCategory == category
                            ) {
                                selectedCategory = category
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            
            ForEach(groupedApps, id: \.0) { category, apps in
                Section {
                    ForEach(apps) { app in
                        AppRuleRow(app: app) { action in
                            updateAppAction(app: app, action: action)
                        }
                    }
                } header: {
                    Text(category.displayName)
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索 App")
        .navigationTitle("App 规则")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        setAllAppsAction(.proxy)
                    } label: {
                        Label("全部代理", systemImage: "globe")
                    }
                    
                    Button {
                        setAllAppsAction(.direct)
                    } label: {
                        Label("全部直连", systemImage: "bolt.horizontal")
                    }
                    
                    Divider()
                    
                    Button {
                        resetToDefaults()
                    } label: {
                        Label("恢复默认", systemImage: "arrow.counterclockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
    
    private func updateAppAction(app: AppDomainMapping, action: RuleAction) {
        guard let index = appMappings.firstIndex(where: { $0.id == app.id }) else { return }
        appMappings[index].isEnabled = true
        saveAppRules(app: appMappings[index], action: action)
    }
    
    private func setAllAppsAction(_ action: RuleAction) {
        for app in appMappings {
            saveAppRules(app: app, action: action)
        }
    }
    
    private func resetToDefaults() {
        appMappings = AppMappingPresets.all
        do {
            try ConfigStorage.shared.saveAppMappings(appMappings)
            clearAppRules()
        } catch {
            print("Failed to reset app mappings: \(error)")
        }
    }
    
    private func saveAppRules(app: AppDomainMapping, action: RuleAction) {
        do {
            var rules = try ConfigStorage.shared.loadRules()
            
            rules.removeAll { rule in
                if case .appGroup(let groupName) = rule.type {
                    return groupName == app.bundleId
                }
                return false
            }
            
            let newRule = Rule(
                type: .appGroup(app.bundleId),
                action: action,
                note: app.appName,
                isEnabled: true,
                priority: rules.count
            )
            rules.append(newRule)
            
            try ConfigStorage.shared.saveRules(rules)
        } catch {
            print("Failed to save app rule: \(error)")
        }
    }
    
    private func clearAppRules() {
        do {
            var rules = try ConfigStorage.shared.loadRules()
            rules.removeAll { rule in
                if case .appGroup = rule.type {
                    return true
                }
                return false
            }
            try ConfigStorage.shared.saveRules(rules)
        } catch {
            print("Failed to clear app rules: \(error)")
        }
    }
}

struct AppRuleRow: View {
    let app: AppDomainMapping
    let onActionSelected: (RuleAction) -> Void
    
    @State private var selectedAction: RuleAction = .direct
    
    var body: some View {
        HStack {
            AppIconView(iconName: app.iconName, appName: app.appName)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(app.appName)
                    .font(.body)
                
                Text("\(app.domains.count) 个域名")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Picker("", selection: $selectedAction) {
                ForEach(RuleAction.allCases, id: \.self) { action in
                    Text(action.displayName).tag(action)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 150)
            .onChange(of: selectedAction) { newValue in
                onActionSelected(newValue)
            }
        }
        .padding(.vertical, 4)
    }
}

struct AppIconView: View {
    let iconName: String?
    let appName: String
    
    var body: some View {
        Group {
            if let iconName = iconName {
                Image(iconName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.2))
                    
                    Text(String(appName.prefix(1)))
                        .font(.headline)
                        .foregroundColor(.gray)
                }
            }
        }
        .frame(width: 40, height: 40)
        .cornerRadius(8)
    }
}

struct CategoryChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? Color.blue : Color.gray.opacity(0.15))
                .foregroundColor(isSelected ? .white : .primary)
                .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationView {
        AppRulesView()
    }
}
