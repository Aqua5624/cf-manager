import SwiftUI

struct ContentView: View {
    @EnvironmentObject var auth: AuthStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            GlassBackground()
            content
            // アプリスイッチャー等で中身を見せない（scenePhase が active 以外は覆う）
            if scenePhase != .active {
                GlassBackground()
                Image(systemName: "lock.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.white)
            }
        }
        .task { auth.bootstrap() }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background:
                auth.didEnterBackground()
            case .active:
                auth.willEnterForeground()
                if auth.phase == .locked {
                    Task { await auth.unlock() }
                }
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch auth.phase {
        case .loading:
            ProgressView().tint(.white)
        case .setup:
            SetupView()
        case .locked:
            LockView()
        case .unlocked:
            MainTabView()
        }
    }
}

struct LockView: View {
    @EnvironmentObject var auth: AuthStore
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "cloud.fill")
                .font(.system(size: 56))
                .foregroundStyle(.orange)
            Text("CF Manager")
                .font(.title.bold())
                .foregroundStyle(.white)
            Text("ロックされています")
                .foregroundStyle(.white.opacity(0.8))
            Button {
                Task { await auth.unlock() }
            } label: {
                Label("Face ID で開く", systemImage: "faceid")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.glassProminent)
        }
        .padding(32)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding()
        .task { await auth.unlock() }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            Tab("概要", systemImage: "square.grid.2x2.fill") {
                OverviewView()
            }
            Tab("Workers", systemImage: "hammer.fill") {
                WorkersView()
            }
            Tab("ドメイン", systemImage: "globe") {
                DomainsView()
            }
            Tab("ゾーン", systemImage: "shield.fill") {
                ZonesView()
            }
            Tab("設定", systemImage: "gearshape.fill") {
                SettingsView()
            }
        }
    }
}
