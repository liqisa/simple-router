import SwiftUI

struct UnmatchedDomainsView: View {
    @StateObject private var viewModel = UnmatchedDomainsViewModel()
    @State private var selectedDomain: UnmatchedDomainRecord?
    @State private var showingAssignSheet = false
    @State private var showingStatistics = false
    
    var body: some View {
        List {
            statisticsSection
            
            if !viewModel.domains.isEmpty {
                domainsSection
            } else {
                emptyStateView
            }
        }
        .navigationTitle("未匹配域名")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(action: { showingStatistics = true }) {
                        Label("查看统计", systemImage: "chart.pie")
                    }
                    Button(action: viewModel.generateMappings) {
                        Label("生成映射建议", systemImage: "wand.and.stars")
                    }
                    Divider()
                    Button(role: .destructive, action: viewModel.clearAll) {
                        Label("清除所有", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .refreshable {
            viewModel.refresh()
        }
        .sheet(isPresented: $showingAssignSheet) {
            if let domain = selectedDomain {
                AssignAppSheet(domain: domain) { appName in
                    viewModel.assignToApp(domain.domain, appName: appName)
                    showingAssignSheet = false
                }
            }
        }
        .sheet(isPresented: $showingStatistics) {
            UnmatchedStatisticsView(statistics: viewModel.statistics)
        }
    }
    
    private var statisticsSection: some View {
        Section {
            HStack {
                StatCard(
                    title: "未匹配域名",
                    value: "\(viewModel.statistics.totalDomains)",
                    icon: "globe",
                    color: .orange
                )
                StatCard(
                    title: "总请求数",
                    value: "\(viewModel.statistics.totalRequests)",
                    icon: "arrow.up.arrow.down",
                    color: .blue
                )
            }
            HStack {
                StatCard(
                    title: "已忽略",
                    value: "\(viewModel.statistics.ignoredCount)",
                    icon: "eye.slash",
                    color: .gray
                )
                StatCard(
                    title: "已分配",
                    value: "\(viewModel.statistics.assignedCount)",
                    icon: "checkmark.circle",
                    color: .green
                )
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
    
    private var domainsSection: some View {
        Section(header: Text("域名列表（按请求数排序）")) {
            ForEach(viewModel.domains) { record in
                UnmatchedDomainRow(record: record, analysis: viewModel.getAnalysis(for: record.domain))
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            viewModel.removeDomain(record.domain)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        
                        Button {
                            viewModel.ignoreDomain(record.domain)
                        } label: {
                            Label("忽略", systemImage: "eye.slash")
                        }
                        .tint(.gray)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            selectedDomain = record
                            showingAssignSheet = true
                        } label: {
                            Label("分配", systemImage: "arrow.right.circle")
                        }
                        .tint(.blue)
                    }
            }
        }
    }
    
    private var emptyStateView: some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.green)
                Text("所有域名都已匹配")
                    .font(.headline)
                Text("当有新的未匹配域名时会显示在这里")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        }
    }
}

struct UnmatchedDomainRow: View {
    let record: UnmatchedDomainRecord
    let analysis: DomainAnalysisResult?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(record.domain)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                if record.isIgnored {
                    Text("已忽略")
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.gray.opacity(0.2))
                        .cornerRadius(4)
                }
            }
            
            HStack(spacing: 12) {
                Label("\(record.requestCount)", systemImage: "number")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Label(TrafficUnit.format(bytes: record.totalBytes), systemImage: "arrow.up.arrow.down")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                if let pattern = analysis?.domainPattern {
                    Text(pattern.displayName)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(patternColor(pattern).opacity(0.2))
                        .foregroundColor(patternColor(pattern))
                        .cornerRadius(4)
                }
            }
            
            if let suggestion = analysis?.possibleApps.first {
                HStack {
                    Image(systemName: "lightbulb.fill")
                        .foregroundColor(.yellow)
                        .font(.caption)
                    Text("可能是: \(suggestion.appName)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("(\(Int(suggestion.confidence * 100))%)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            
            if let assigned = record.userAssignedApp {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption)
                    Text("已分配至: \(assigned)")
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
        }
        .padding(.vertical, 4)
    }
    
    private func patternColor(_ pattern: DomainPattern) -> Color {
        switch pattern {
        case .cdn: return .blue
        case .api: return .purple
        case .tracking: return .orange
        case .ads: return .red
        case .media: return .green
        case .unknown: return .gray
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                Spacer()
            }
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

struct AssignAppSheet: View {
    let domain: UnmatchedDomainRecord
    let onAssign: (String) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var customAppName = ""
    
    private var filteredApps: [AppDomainMapping] {
        if searchText.isEmpty {
            return AppMappingPresets.all
        }
        return AppMappingPresets.all.filter {
            $0.appName.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    var body: some View {
        NavigationView {
            List {
                Section(header: Text("域名")) {
                    Text(domain.domain)
                        .font(.system(.body, design: .monospaced))
                }
                
                Section(header: Text("自定义 App 名称")) {
                    HStack {
                        TextField("输入 App 名称", text: $customAppName)
                        if !customAppName.isEmpty {
                            Button("确定") {
                                onAssign(customAppName)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                
                Section(header: Text("或选择已有 App")) {
                    ForEach(filteredApps) { app in
                        Button {
                            onAssign(app.appName)
                        } label: {
                            HStack {
                                Text(app.appName)
                                Spacer()
                                Text(app.category.displayName)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索 App")
            .navigationTitle("分配到 App")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct UnmatchedStatisticsView: View {
    let statistics: UnmatchedDomainStatistics
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            List {
                Section(header: Text("概览")) {
                    StatRow(title: "未匹配域名总数", value: "\(statistics.totalDomains)")
                    StatRow(title: "总请求数", value: "\(statistics.totalRequests)")
                    StatRow(title: "总流量", value: TrafficUnit.format(bytes: statistics.totalBytes))
                    StatRow(title: "已忽略", value: "\(statistics.ignoredCount)")
                    StatRow(title: "已分配", value: "\(statistics.assignedCount)")
                }
                
                Section(header: Text("域名类型分布")) {
                    ForEach(Array(statistics.patternDistribution.keys), id: \.self) { pattern in
                        if let count = statistics.patternDistribution[pattern] {
                            StatRow(title: pattern.displayName, value: "\(count)")
                        }
                    }
                }
                
                Section(header: Text("可能的来源公司")) {
                    ForEach(Array(statistics.companyDistribution.keys.sorted {
                        (statistics.companyDistribution[$0] ?? 0) > (statistics.companyDistribution[$1] ?? 0)
                    }), id: \.self) { company in
                        if let count = statistics.companyDistribution[company] {
                            StatRow(title: company, value: "\(count) 个域名")
                        }
                    }
                }
            }
            .navigationTitle("统计信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct StatRow: View {
    let title: String
    let value: String
    
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
        }
    }
}

@MainActor
class UnmatchedDomainsViewModel: ObservableObject {
    @Published var domains: [UnmatchedDomainRecord] = []
    @Published var statistics: UnmatchedDomainStatistics
    
    private var analysisCache: [String: DomainAnalysisResult] = [:]
    private let tracker = UnmatchedDomainTracker.shared
    
    init() {
        self.statistics = UnmatchedDomainStatistics(
            totalDomains: 0,
            totalRequests: 0,
            totalBytes: 0,
            patternDistribution: [:],
            companyDistribution: [:],
            ignoredCount: 0,
            assignedCount: 0
        )
        refresh()
    }
    
    func refresh() {
        #if DEBUG
        domains = MockDataGenerator.shared.generateUnmatchedDomains()
        statistics = UnmatchedDomainStatistics(
            totalDomains: domains.count,
            totalRequests: domains.reduce(0) { $0 + $1.requestCount },
            totalBytes: domains.reduce(0) { $0 + $1.totalBytes },
            patternDistribution: [.cdn: 3, .api: 2, .tracking: 1, .ads: 1, .media: 1],
            companyDistribution: ["字节跳动": 2, "腾讯": 2, "未知": 4],
            ignoredCount: 0,
            assignedCount: 0
        )
        #else
        domains = tracker.getUnignoredDomains()
        statistics = tracker.getStatistics()
        #endif
        
        for domain in domains {
            if analysisCache[domain.domain] == nil {
                analysisCache[domain.domain] = tracker.analyzeDomain(domain.domain)
            }
        }
    }
    
    func getAnalysis(for domain: String) -> DomainAnalysisResult? {
        return analysisCache[domain]
    }
    
    func ignoreDomain(_ domain: String) {
        tracker.ignoreDomain(domain)
        refresh()
    }
    
    func removeDomain(_ domain: String) {
        tracker.removeDomain(domain)
        refresh()
    }
    
    func assignToApp(_ domain: String, appName: String) {
        tracker.assignToApp(domain, appName: appName)
        refresh()
    }
    
    func clearAll() {
        tracker.clearAll()
        refresh()
    }
    
    func generateMappings() {
        let suggested = tracker.generateSuggestedMappings()
        Logger.shared.info("Generated \(suggested.count) suggested mappings")
    }
}
