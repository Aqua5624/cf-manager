import SwiftUI

/// 概要：アカウント / 全ゾーン（総件数は API の total_count を表示）/ 件数 / 認証状態
struct OverviewView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var accounts: [CFAccount] = []
    @State private var zones: [CFZone] = []
    @State private var zoneTotalCount: Int?
    @State private var workerCount: Int?
    @State private var domainCount: Int?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if isLoading {
                        ProgressView("読み込み中…").tint(.white).padding(.top, 40)
                    } else if let errorMessage {
                        ErrorCard(message: errorMessage)
                    } else {
                        authCard
                        countsRow
                        zonesCard
                        accountsCard
                    }
                }
                .padding()
            }
            .navigationTitle("概要")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private var authCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Label("認証状態", systemImage: "checkmark.shield.fill")
                    .font(.headline)
                if let creds = KeychainStore.load() {
                    Text(creds.method == .token ? "方式：APIトークン" : "方式：Global API Key")
                        .font(.subheadline)
                    Text(creds.maskedSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("接続先：api.cloudflare.com（端末から直接）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var countsRow: some View {
        HStack(spacing: 12) {
            countCard(title: "ゾーン", value: zoneTotalCount.map(String.init) ?? "\(zones.count)", note: "API総件数")
            countCard(title: "Workers", value: workerCount.map(String.init) ?? "—", note: "全アカウント")
            countCard(title: "ドメイン", value: domainCount.map(String.init) ?? "—", note: "Workers用")
        }
    }

    private func countCard(title: String, value: String, note: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.title2.bold())
                Text(title).font(.caption.bold())
                Text(note).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var zonesCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("ゾーン（全 \(zoneTotalCount ?? zones.count) 件）", systemImage: "shield.fill")
                    .font(.headline)
                if zones.isEmpty {
                    Text("ゾーンがありません").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(zones) { zone in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(zone.name).font(.subheadline.bold())
                            Text(zone.plan?.name ?? "—")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(zone.status ?? "—")
                            .font(.caption.bold())
                            .foregroundStyle(zone.status == "active" ? .green : .orange)
                    }
                    if zone.id != zones.last?.id { Divider() }
                }
            }
        }
    }

    private var accountsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("アカウント", systemImage: "person.crop.circle.fill")
                    .font(.headline)
                ForEach(accounts) { account in
                    HStack {
                        Text(account.name).font(.subheadline)
                        Spacer()
                        Text(account.type ?? "")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if account.id != accounts.last?.id { Divider() }
                }
            }
        }
    }

    private func load() async {
        guard let api = auth.api else { return }
        isLoading = true
        errorMessage = nil
        do {
            accounts = try await api.fetchAccounts()
            // ゾーンは全ページ取得。totalCount は API の total_count をそのまま使う
            let zoneResult = try await api.fetchZones()
            zones = zoneResult.zones
            zoneTotalCount = zoneResult.totalCount ?? zoneResult.zones.count
            // Workers / ドメインは全アカウント分を合算する（先頭アカウントだけで打ち切らない）
            var workers = 0
            var domains = 0
            for account in accounts {
                workers += (try? await api.fetchWorkers(accountId: account.id))?.count ?? 0
                domains += (try? await api.fetchCustomDomains(accountId: account.id))?.count ?? 0
            }
            workerCount = workers
            domainCount = domains
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}
