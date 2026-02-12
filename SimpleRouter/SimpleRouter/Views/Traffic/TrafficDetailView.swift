import SwiftUI

struct TrafficDetailView: View {
    let appGroup: String
    let timeFilter: TrafficTimeFilter
    
    @State private var trafficRecords: [TrafficRecord] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    
    private var domainSummaries: [DomainTrafficSummary] {
        var summaries: [String: DomainTrafficSummary] = [:]
        
        for record in trafficRecords {
            if var existing = summaries[record.domain] {
                existing.uploadBytes += record.uploadBytes
                existing.downloadBytes += record.downloadBytes
                existing.connectionCount += record.connectionCount
                if record.action.lowercased() == "proxy" {
                    existing.proxyBytes += record.uploadBytes + record.downloadBytes
                } else {
                    existing.directBytes += record.uploadBytes + record.downloadBytes
                }
                summaries[record.domain] = existing
            } else {
                let isProxy = record.action.lowercased() == "proxy"
                summaries[record.domain] = DomainTrafficSummary(
                    domain: record.domain,
                    uploadBytes: record.uploadBytes,
                    downloadBytes: record.downloadBytes,
                    connectionCount: record.connectionCount,
                    proxyBytes: isProxy ? record.uploadBytes + record.downloadBytes : 0,
                    directBytes: isProxy ? 0 : record.uploadBytes + record.downloadBytes
                )
            }
        }
        
        return summaries.values.sorted { $0.totalBytes > $1.totalBytes }
    }
    
    private var totalTraffic: Int64 {
        trafficRecords.reduce(0) { $0 + $1.uploadBytes + $1.downloadBytes }
    }
    
    private var proxyTraffic: Int64 {
        trafficRecords.filter { $0.action.lowercased() == "proxy" }
            .reduce(0) { $0 + $1.uploadBytes + $1.downloadBytes }
    }
    
    private var directTraffic: Int64 {
        trafficRecords.filter { $0.action.lowercased() == "direct" }
            .reduce(0) { $0 + $1.uploadBytes + $1.downloadBytes }
    }
    
    private var proxyPercentage: Double {
        guard totalTraffic > 0 else { return 0 }
        return Double(proxyTraffic) / Double(totalTraffic)
    }
    
    private var directPercentage: Double {
        guard totalTraffic > 0 else { return 0 }
        return Double(directTraffic) / Double(totalTraffic)
    }
    
    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
            } else if let error = errorMessage {
                errorView(message: error)
            } else if trafficRecords.isEmpty {
                emptyView
            } else {
                contentView
            }
        }
        .navigationTitle(appGroup)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadTrafficData()
        }
    }
    
    private var contentView: some View {
        List {
            trafficOverviewSection
            trafficDistributionSection
            domainListSection
        }
        .listStyle(InsetGroupedListStyle())
        .refreshable {
            loadTrafficData()
        }
    }
    
    private var trafficOverviewSection: some View {
        Section(header: Text("流量概览")) {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text("总流量")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(TrafficUnit.format(totalTraffic))
                        .font(.title)
                        .fontWeight(.bold)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 16) {
                        StatItem(
                            title: "上传",
                            value: TrafficUnit.format(trafficRecords.reduce(0) { $0 + $1.uploadBytes }),
                            color: .green
                        )
                        StatItem(
                            title: "下载",
                            value: TrafficUnit.format(trafficRecords.reduce(0) { $0 + $1.downloadBytes }),
                            color: .orange
                        )
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }
    
    private var trafficDistributionSection: some View {
        Section(header: Text("代理 vs 直连")) {
            VStack(spacing: 16) {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        if proxyPercentage > 0 {
                            Rectangle()
                                .fill(Color.purple)
                                .frame(width: geometry.size.width * proxyPercentage)
                        }
                        if directPercentage > 0 {
                            Rectangle()
                                .fill(Color.green)
                                .frame(width: geometry.size.width * directPercentage)
                        }
                    }
                    .cornerRadius(6)
                }
                .frame(height: 24)
                
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.purple)
                            .frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("代理")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(TrafficUnit.format(proxyTraffic))
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text(String(format: "%.1f%%", proxyPercentage * 100))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Spacer()
                    
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("直连")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(TrafficUnit.format(directTraffic))
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text(String(format: "%.1f%%", directPercentage * 100))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }
    
    private var domainListSection: some View {
        Section(header: Text("域名列表 (\(domainSummaries.count))")) {
            ForEach(domainSummaries) { summary in
                DomainRowView(summary: summary)
            }
        }
    }
    
    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "globe")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("暂无流量数据")
                .font(.headline)
                .foregroundColor(.secondary)
        }
    }
    
    private func errorView(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundColor(.orange)
            Text("加载失败")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("重试") {
                loadTrafficData()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
    
    private func loadTrafficData() {
        isLoading = true
        errorMessage = nil
        
        #if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.trafficRecords = MockDataGenerator.shared.generateTrafficRecords(for: appGroup)
            self.isLoading = false
        }
        #else
        let range = timeFilter.dateRange
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let records = try TrafficStorage.shared.fetchTrafficRecordsByAppGroup(
                    appGroup,
                    from: range.start,
                    to: range.end
                )
                DispatchQueue.main.async {
                    self.trafficRecords = records
                    self.isLoading = false
                }
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
        #endif
    }
}

struct DomainTrafficSummary: Identifiable {
    let id = UUID()
    let domain: String
    var uploadBytes: Int64
    var downloadBytes: Int64
    var connectionCount: Int
    var proxyBytes: Int64
    var directBytes: Int64
    
    var totalBytes: Int64 {
        uploadBytes + downloadBytes
    }
    
    var isProxy: Bool {
        proxyBytes > directBytes
    }
}

struct StatItem: View {
    let title: String
    let value: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(color)
        }
    }
}

struct DomainRowView: View {
    let summary: DomainTrafficSummary
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(summary.domain)
                    .font(.subheadline)
                    .lineLimit(1)
                
                HStack(spacing: 8) {
                    Label(TrafficUnit.format(summary.uploadBytes), systemImage: "arrow.up")
                        .font(.caption2)
                        .foregroundColor(.green)
                    Label(TrafficUnit.format(summary.downloadBytes), systemImage: "arrow.down")
                        .font(.caption2)
                        .foregroundColor(.orange)
                    Text("\(summary.connectionCount) 连接")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                Text(TrafficUnit.format(summary.totalBytes))
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                connectionTypeTag
            }
        }
        .padding(.vertical, 4)
    }
    
    private var connectionTypeTag: some View {
        Group {
            if summary.proxyBytes > 0 && summary.directBytes > 0 {
                HStack(spacing: 4) {
                    Text("混合")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.2))
                        .foregroundColor(.blue)
                        .cornerRadius(4)
                }
            } else if summary.proxyBytes > 0 {
                Text("代理")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.2))
                    .foregroundColor(.purple)
                    .cornerRadius(4)
            } else {
                Text("直连")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.2))
                    .foregroundColor(.green)
                    .cornerRadius(4)
            }
        }
    }
}

#Preview {
    NavigationView {
        TrafficDetailView(appGroup: "微信", timeFilter: .today)
    }
}
