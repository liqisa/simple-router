import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0
    
    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView()
                .tabItem {
                    Label("Dashboard", systemImage: "gauge.medium")
                }
                .tag(0)
            
            TrafficView()
                .tabItem {
                    Label("Traffic", systemImage: "arrow.up.arrow.down")
                }
                .tag(1)
            
            RulesView()
                .tabItem {
                    Label("Rules", systemImage: "list.bullet.rectangle")
                }
                .tag(2)
            
            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(3)
        }
    }
}

struct DashboardView: View {
    var body: some View {
        NavigationView {
            Text("Dashboard")
                .navigationTitle("Dashboard")
        }
        .navigationViewStyle(.stack)
    }
}

struct TrafficView: View {
    var body: some View {
        NavigationView {
            Text("Traffic")
                .navigationTitle("Traffic")
        }
        .navigationViewStyle(.stack)
    }
}

struct RulesView: View {
    var body: some View {
        NavigationView {
            Text("Rules")
                .navigationTitle("Rules")
        }
        .navigationViewStyle(.stack)
    }
}

struct SettingsView: View {
    var body: some View {
        NavigationView {
            Text("Settings")
                .navigationTitle("Settings")
        }
        .navigationViewStyle(.stack)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
