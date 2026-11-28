import SwiftUI

/// Workers 一覧（全アカウント分を集約）＋詳細（設定・バインディング概要）
struct WorkersView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var sections: [(account: CFAccount, scripts: [CFWorkerScript])] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("読み込み中…")
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.subheadline)
                } else if sections.allSatisfy({ $0.scripts.isEmpty }) {
                    Text("Worker がありません").foregroundStyle(.secondary)
                }
                ForEach(sections, id: \.account.id) { section in
                    Section(section.account.name) {
                        ForEach(section.scripts) { script in
                            NavigationLink {
                                WorkerDetailView(accountId: section.account.id, script: script)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(script.id).font(.subheadline.bold())
                                    Text("更新：\(DateDisplay.format(script.modified_on))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Workers")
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
            var result: [(CFAccount, [CFWorkerScript])] = []
            for account in accounts { // 全アカウント分を集める
                let scripts = try await api.fetchWorkers(accountId: account.id)
                result.append((account, scripts))
            }
            sections = result
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}

struct WorkerDetailView: View {
    @EnvironmentObject var auth: AuthStore
    let accountId: String
    let script: CFWorkerScript
    @State private var settings: CFWorkerSettings?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        row("作成", DateDisplay.format(script.created_on))
                        row("更新", DateDisplay.format(script.modified_on))
                        row("互換日", script.compatibility_date ?? "—")
                        row("Usage Model", script.usage_model ?? "—")
                        row("ハンドラ", (script.handlers ?? []).joined(separator: ", "))
                    }
                }
                if let settings {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("設定", systemImage: "gearshape.fill").font(.headline)
                            row("互換日", settings.compatibility_date ?? "—")
                            row("Usage Model", settings.usage_model ?? "—")
                            row("Observability",
                                (settings.observability?.enabled ?? false) ? "有効" : "無効 / 未設定")
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("バインディング（\((settings.bindings ?? []).count)件）",
                                  systemImage: "link")
                                .font(.headline)
                            if (settings.bindings ?? []).isEmpty {
                                Text("バインディングはありません")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(Array((settings.bindings ?? []).enumerated()), id: \.offset) { _, binding in
                                HStack {
                                    Text(binding.name ?? "—").font(.subheadline.bold())
                                    Spacer()
                                    Text(binding.type ?? "")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else if let errorMessage {
                    ErrorCard(message: errorMessage)
                } else {
                    ProgressView("設定を読み込み中…").tint(.white)
                }
            }
            .padding()
        }
        .navigationTitle(script.id)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSettings() }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline)
        }
    }

    private func loadSettings() async {
        guard let api = auth.api else { return }
        do {
            settings = try await api.fetchWorkerSettings(accountId: accountId, scriptName: script.id)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
