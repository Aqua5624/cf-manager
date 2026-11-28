import SwiftUI

@main
struct CFManagerApp: App {
    @StateObject private var auth = AuthStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
                .tint(.cfOrange)
        }
    }
}

extension Color {
    /// Cloudflare オレンジ（アプリのアクセント色、Aqua 指定 #F48120）
    static let cfOrange = Color(red: 244.0 / 255.0, green: 129.0 / 255.0, blue: 32.0 / 255.0)
}

/// アプリ全体の背景（Liquid Glass 向けグラデーション）
struct GlassBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color.cfOrange,
                Color(red: 0.45, green: 0.22, blue: 0.08),
                Color(red: 0.08, green: 0.06, blue: 0.05),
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
