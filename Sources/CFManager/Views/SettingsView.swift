import SwiftUI

/// 設定：認証方式（マスク表示）/ 認証情報の消去 / トークン権限ガイド / バージョン
struct SettingsView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var confirmWipe = false

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    authCard
                    permissionCard
                    aboutCard
                    wipeCard
                }
                .padding()
            }
            .navigationTitle("設定")
        }
    }

    private var authCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("認証情報", systemImage: "key.fill").font(.headline)
                if let creds = KeychainStore.load() {
                    Text(creds.method == .token ? "方式：APIトークン" : "方式：Global API Key（全権）")
                        .font(.subheadline)
                    Text(creds.maskedSummary)
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("保存された認証情報はありません").font(.subheadline)
                }
                Text("保存先：Keychain（この端末のみ・同期なし）。全文は表示しません。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var permissionCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("トークンに付ける権限の目安", systemImage: "checklist")
                    .font(.headline)
                Text("最初に広めのトークンを1回作っておくと、「権限がありません」で止まりにくくなります。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach([
                    "Account / Workers Scripts：Edit（Workers一覧・詳細）",
                    "Account / Workers Custom Domains：Read",
                    "Zone / Zone：Read（ゾーン一覧）",
                    "Zone / DNS：Edit（DNSレコードの追加・編集・削除）",
                    "Zone / Zone Settings：Read",
                    "Zone / Firewall Services：Edit（WAFルールの表示）",
                    "Zone / Analytics：Read（アクセス解析・UA集計）",
                    "Zone / Cache Purge：Purge（キャッシュパージ）",
                    "Account / Pages：Edit（将来用）",
                ], id: \.self) { line in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green).font(.caption)
                        Text(line).font(.caption)
                    }
                }
                Text("対象リソースは「全アカウント / 全ゾーン」にしておくと、ドメインを取りこぼしません。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var aboutCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("このアプリについて", systemImage: "info.circle.fill").font(.headline)
                Text("CF Manager v\(version)")
                    .font(.subheadline)
                Text("Cloudflare 公式アプリではありません。端末から api.cloudflare.com へ直接通信し、認証情報を外部サーバーへ送ることはありません。iOS 26 以降専用（Liquid Glass）です。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var wipeCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("認証情報を消去", systemImage: "trash.fill").font(.headline)
                Text("Keychain から認証情報を完全に消し、セットアップ画面に戻ります。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("消去する", role: .destructive) { confirmWipe = true }
                    .buttonStyle(.glass)
            }
        }
        .confirmationDialog("認証情報を消去しますか？",
                            isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("消去する", role: .destructive) { auth.wipe() }
            Button("キャンセル", role: .cancel) {}
        }
    }
}
