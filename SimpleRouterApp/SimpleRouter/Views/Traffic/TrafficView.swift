import SwiftUI

enum TrafficTimeFilter: String, CaseIterable {
    case today = "今日"
    case week = "本周"
    case month = "本月"
    
    var dateRange: (start: Date, end: Date) {
        let calendar = Calendar.current
        let now = Date()
        
        switch self {
        case .today:
            let start = calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? now
            return (start, end)
        case .week:
            let start = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) ?? now
            let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) ?? now
            return (start, end)
        case .month:
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            let end = calendar.date(byAdding: .month, value: 1, to: start) ?? now
            return (start, end)
        }
    }
}

struct TrafficView: View {
    @State private var selectedFilter: TrafficTimeFilter = .today
    @State private var trafficSummaries: [TrafficSummary] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                filterPicker
                
                if isLoading {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle())
                    Spacer()
                } else if let error = errorMessage {
                    Spacer()
                    errorView(message: error)
                    Spacer()
                } else if trafficSummaries.isEmpty {
                    Spacer()
                    emptyView
                    Spacer()
                } else {
                    trafficList
                }
            }
            .navigationTitle("流量统计")
            .onAppear {
                loadTrafficData()
            }
            .onChange(of: selectedFilter) { _ in
                loadTrafficData()
            }
        }
    }
    
    private var filterPicker: some View {
        Picker("时间筛选", selection: $selectedFilter) {
            ForEach(TrafficTimeFilter.allCases, id: \.self) { filter in
                Text(filter.rawValue).tag(filter)
            }
        }
        .pickerStyle(SegmentedPickerStyle())
        .padding()
    }
    
    private var trafficList: some View {
        List {
            totalTrafficSection
            appTrafficSection
            unmatchedDomainsSection
        }
        .listStyle(InsetGroupedListStyle())
        .refreshable {
            loadTrafficData()
        }
    }
    
    private var totalTrafficSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("总流量")
                        .font(.headline)
                    Text(TrafficUnit.format(totalTraffic))
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.blue)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 16) {
                        VStack(alignment: .trailing) {
                            Text("上传")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(TrafficUnit.format(totalUpload))
                                .font(.subheadline)
                                .foregroundColor(.green)
                        }
                        VStack(alignment: .trailing) {
                            Text("下载")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(TrafficUnit.format(totalDownload))
                                .font(.subheadline)
                                .foregroundColor(.orange)
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }
    
    private var appTrafficSection: some View {
        Section(header: Text("应用排行")) {
            ForEach(Array(trafficSummaries.enumerated()), id: \.element.appGroup) { index, summary in
                NavigationLink(destination: TrafficDetailView(appGroup: summary.appGroup, timeFilter: selectedFilter)) {
                    TrafficRowView(rank: index + 1, summary: summary)
                }
            }
        }
    }
    
    private var unmatchedDomainsSection: some View {
        Section {
            NavigationLink(destination: UnmatchedDomainsView()) {
                HStack {
                    Image(systemName: "questionmark.circle")
                        .foregroundColor(.orange)
                    VStack(alignment: .leading) {
                        Text("未匹配域名")
                        Text("查看未能识别的域名")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
            }
        }
    }
    
    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("暂无流量数据")
                .font(.headline)
                .foregroundColor(.secondary)
            Text("开始使用网络后将显示流量统计")
                .font(.subheadline)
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
    
    private var totalTraffic: Int64 {
        trafficSummaries.reduce(0) { $0 + $1.totalTraffic }
    }
    
    private var totalUpload: Int64 {
        trafficSummaries.reduce(0) { $0 + $1.totalUpload }
    }
    
    private var totalDownload: Int64 {
        trafficSummaries.reduce(0) { $0 + $1.totalDownload }
    }
    
    private func loadTrafficData() {
        isLoading = true
        errorMessage = nil
        
        #if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.trafficSummaries = MockDataGenerator.shared.generateTrafficSummaries()
            self.isLoading = false
        }
        #else
        let range = selectedFilter.dateRange
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let summaries = try TrafficStorage.shared.getTrafficSummary(from: range.start, to: range.end)
                DispatchQueue.main.async {
                    self.trafficSummaries = summaries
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

struct TrafficRowView: View {
    let rank: Int
    let summary: TrafficSummary
    
    var body: some View {
        HStack(spacing: 12) {
            rankBadge
            
            VStack(alignment: .leading, spacing: 4) {
                Text(summary.appGroup)
                    .font(.headline)
                    .lineLimit(1)
                
                HStack(spacing: 8) {
                    Label(TrafficUnit.format(summary.totalUpload), systemImage: "arrow.up")
                        .font(.caption)
                        .foregroundColor(.green)
                    Label(TrafficUnit.format(summary.totalDownload), systemImage: "arrow.down")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                Text(TrafficUnit.format(summary.totalTraffic))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                
                trafficTypeIndicator
            }
        }
        .padding(.vertical, 4)
    }
    
    private var rankBadge: some View {
        ZStack {
            Circle()
                .fill(rankColor)
                .frame(width: 28, height: 28)
            Text("\(rank)")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.white)
        }
    }
    
    private var rankColor: Color {
        switch rank {
        case 1: return .yellow
        case 2: return .gray
        case 3: return .orange
        default: return .blue.opacity(0.6)
        }
    }
    
    private var trafficTypeIndicator: some View {
        HStack(spacing: 4) {
            if summary.proxyTraffic > 0 {
                Text("代理")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.2))
                    .foregroundColor(.purple)
                    .cornerRadius(4)
            }
            if summary.directTraffic > 0 {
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
    TrafficView()
}
