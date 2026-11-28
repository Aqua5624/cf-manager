import SwiftUI

@main
struct CFManagerApp: App {
    @StateObject private var auth = AuthStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
        }
    }
}

/// アプリ全体の背景（Liquid Glass 向けグラデーション）
struct GlassBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.98, green: 0.55, blue: 0.25),
                Color(red: 0.35, green: 0.45, blue: 0.95),
                Color(red: 0.10, green: 0.12, blue: 0.30),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

/// ガラスのカード
struct GlassCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}

/// エラー表示（日本語メッセージ）
struct ErrorCard: View {
    let message: String
    var body: some View {
        GlassCard {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(.red)
        }
    }
}
