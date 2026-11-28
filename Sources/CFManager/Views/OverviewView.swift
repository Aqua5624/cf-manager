import SwiftUI

/// 概要：アカウント / 全ゾーン（総件数は API の total_count を表示）/ 件数 / 認証状態
struct OverviewView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var accounts: [CFAccount] = []
    @State private var zones: [CFZone] = []
    @State private var zoneTotalCount: Int?
    @State private var workerCount: Int?
    @State private var domainCount: Int?
    @State private var activityLogs: [CFAuditLog] = []
    @State private var activityForbidden = false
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
                        statsGrid
                        authCard
                        activitySection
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

    /// 上部の統計グリッド（2x2）。すべて既に取得済みのデータから数える。
    /// 開発モードはゾーンごとの設定取得が要るので、余分なリクエストを撃たず Workers 件数にする。
    private var statsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
            spacing: 12
        ) {
            statCard(icon: "globe", color: .cfOrange,
                     value: "\(zoneTotalCount ?? zones.count)", label: "ドメイン")
            statCard(icon: "checkmark.circle.fill", color: .green,
                     value: "\(zones.filter { $0.status == "active" }.count)", label: "アクティブ")
            statCard(icon: "pause.circle.fill", color: .orange,
                     value: "\(zones.filter { $0.status == "paused" }.count)", label: "一時停止中")
            statCard(icon: "hammer.fill", color: .orange,
                     value: workerCount.map(String.init) ?? "—", label: "Workers")
        }
    }

    private func statCard(icon: String, color: Color, value: String, label: String) -> some View {
        GlassCard {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(value).font(.title.bold())
                    Text(label).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// 最近のアクティビティ（監査ログ）。取得に失敗したら全体は落とさず、
    /// 403 の時だけ小さく注記し、それ以外はセクションごと出さない。
    @ViewBuilder
    private var activitySection: some View {
        if !activityLogs.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("最近のアクティビティ", systemImage: "clock.arrow.circlepath")
                        .font(.headline)
                    ForEach(activityLogs) { log in
                        activityRow(log)
                        if log.id != activityLogs.last?.id { Divider() }
                    }
                }
            }
        } else if activityForbidden {
            Text("最近のアクティビティ：権限がありません（監査ログの読み取り権限が必要です）")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private func activityRow(_ log: CFAuditLog) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(log.displayTitle)
                    .font(.subheadline.bold())
                    .lineLimit(2)
                Spacer()
                if let succeeded = log.succeeded {
                    HStack(spacing: 3) {
                        Image(systemName: succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                        Text(succeeded ? "成功" : "失敗")
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(succeeded ? .green : .red)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: .capsule)
                }
            }
            if let resourceType = log.resourceType, !resourceType.isEmpty {
                Text(resourceType)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if let email = log.actorEmail, !email.isEmpty {
                    Text(email)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(DateDisplay.format(log.whenISO))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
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
            await loadActivity(api: api)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    /// 監査ログは全アカウント分を集めて新しい順に最大20件。
    /// 失敗しても概要全体は落とさない（403 の時だけ注記フラグを立てる）。
    private func loadActivity(api: CloudflareAPI) async {
        var merged: [CFAuditLog] = []
        var sawForbidden = false
        var sawSuccess = false
        for account in accounts {
            do {
                merged.append(contentsOf: try await api.fetchAuditLogs(accountId: account.id))
                sawSuccess = true
            } catch let error as APIError {
                if error.isForbidden { sawForbidden = true }
            } catch {
                // 監査ログの失敗は静かに無視する
            }
        }
        merged.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        activityLogs = Array(merged.prefix(20))
        activityForbidden = !sawSuccess && sawForbidden
    }
}
