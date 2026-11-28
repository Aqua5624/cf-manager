import SwiftUI

/// Workers カスタムドメイン（全アカウント分を集約し、ゾーン名でグループ表示）
struct DomainsView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var domains: [CFCustomDomain] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var grouped: [(zone: String, items: [CFCustomDomain])] {
        let dict = Dictionary(grouping: domains) { $0.zone_name ?? "(ゾーン不明)" }
        return dict.keys.sorted().map { (zone: $0, items: dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("読み込み中…")
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.subheadline)
                } else if domains.isEmpty {
                    Text("カスタムドメインがありません").foregroundStyle(.secondary)
                }
                ForEach(grouped, id: \.zone) { group in
                    Section(group.zone) {
                        ForEach(group.items) { domain in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(domain.hostname).font(.subheadline.bold())
                                    Text("Worker：\(domain.service ?? "—")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text((domain.enabled ?? false) ? "有効" : "無効")
                                    .font(.caption.bold())
                                    .foregroundStyle((domain.enabled ?? false) ? .green : .secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("ドメイン")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        guard let api = auth.api else { return }
        isLoading = true
        errorMessage = nil
        do {
            let accounts = try await api.fetchAccounts()
            var all: [CFCustomDomain] = []
            for account in accounts { // 全アカウント分を集める
                all += try await api.fetchCustomDomains(accountId: account.id)
            }
            domains = all
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}
