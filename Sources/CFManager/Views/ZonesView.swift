import SwiftUI

/// ゾーン一覧（全ページ取得）
struct ZonesView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var zones: [CFZone] = []
    @State private var totalCount: Int?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("読み込み中…")
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.subheadline)
                } else if zones.isEmpty {
                    Text("ゾーンがありません").foregroundStyle(.secondary)
                }
                Section {
                    ForEach(zones) { zone in
                        NavigationLink {
                            ZoneDetailView(zone: zone)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(zone.name).font(.subheadline.bold())
                                Text("\(zone.plan?.name ?? "—") / \(zone.status ?? "—")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    if let totalCount {
                        Text("全 \(totalCount) 件（API総件数）")
                    }
                }
            }
            .navigationTitle("ゾーン")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        guard let api = auth.api else { return }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await api.fetchZones() // 全ページ取得
            zones = result.zones
            totalCount = result.totalCount ?? result.zones.count
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - ゾーン詳細（DNS / WAF / アクセス解析 / 基本操作）

struct ZoneDetailView: View {
    let zone: CFZone
    @State private var section: Section = .dns

    enum Section: String, CaseIterable {
        case dns = "DNS"
        case waf = "WAF"
        case analytics = "アクセス解析"
        case actions = "基本操作"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("表示内容", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding()
            switch section {
            case .dns:
                DNSRecordsView(zone: zone)
            case .waf:
                WAFRulesView(zone: zone)
            case .analytics:
                AnalyticsView(zone: zone)
            case .actions:
                ZoneActionsView(zone: zone)
            }
        }
        .navigationTitle(zone.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - WAF（読み取り専用）

struct WAFRulesView: View {
    @EnvironmentObject var auth: AuthStore
    let zone: CFZone
    @State private var rules: [CFWAFRule] = []
    @State private var isLoading = true
    @State private var forbidden = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if isLoading {
                    ProgressView("読み込み中…").tint(.white).padding(.top, 32)
                } else if forbidden {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("権限がありません", systemImage: "lock.fill").font(.headline)
                            Text("WAF ルールを読むには、トークンに Zone / Firewall Services の権限が必要です。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                } else if let errorMessage {
                    ErrorCard(message: errorMessage)
                } else if rules.isEmpty {
                    Text("カスタムルールはありません")
                        .foregroundStyle(.white.opacity(0.8)).padding(.top, 32)
                } else {
                    ForEach(rules) { rule in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(rule.description ?? "(名前なし)").font(.subheadline.bold())
                                    Spacer()
                                    Text((rule.enabled ?? false) ? "有効" : "無効")
                                        .font(.caption.bold())
                                        .foregroundStyle((rule.enabled ?? false) ? .green : .secondary)
                                }
                                Text("アクション：\(rule.action ?? "—")")
                                    .font(.caption).foregroundStyle(.secondary)
                                if let expression = rule.expression {
                                    Text(expression)
                                        .font(.caption2).foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        guard let api = auth.api else { return }
        isLoading = true
        forbidden = false
        errorMessage = nil
        do {
            rules = try await api.fetchWAFRules(zoneId: zone.id)
        } catch let error as APIError {
            if error.isForbidden { forbidden = true } else {
                errorMessage = error.errorDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - アクセス解析

struct AnalyticsView: View {
    @EnvironmentObject var auth: AuthStore
    let zone: CFZone
    @State private var days = 1
    @State private var summary: AnalyticsSummary?
    @State private var isLoading = true
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("期間", selection: $days) {
                    Text("24時間").tag(1)
                    Text("7日間").tag(7)
                }
                .pickerStyle(.segmented)
                if isLoading {
                    ProgressView("集計中…").tint(.white).padding(.top, 24)
                } else if failed {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("集計を取得できませんでした", systemImage: "chart.bar.xaxis")
                                .font(.headline)
                            Text("Analytics の読み取り権限がない、または集計対象のデータが無い可能性があります。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                } else if let summary {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("合計リクエスト").font(.caption).foregroundStyle(.secondary)
                            Text("\(summary.totalRequests) 件").font(.title2.bold())
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("User Agent 上位", systemImage: "person.crop.circle")
                                .font(.headline)
                            if summary.topUserAgents.isEmpty {
                                Text("データがありません").font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(summary.topUserAgents) { stat in
                                HStack(alignment: .top) {
                                    Text(stat.userAgent)
                                        .font(.caption).lineLimit(2)
                                    Spacer()
                                    Text("\(stat.count)")
                                        .font(.caption.bold())
                                }
                                if stat.id != summary.topUserAgents.last?.id { Divider() }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .task(id: days) { await load() }
    }

    private func load() async {
        guard let api = auth.api else { return }
        isLoading = true
        failed = false
        summary = await api.fetchAnalytics(zoneId: zone.id, days: days)
        if summary == nil { failed = true }
        isLoading = false
    }
}

// MARK: - 基本操作（キャッシュパージ）

struct ZoneActionsView: View {
    @EnvironmentObject var auth: AuthStore
    let zone: CFZone
    @State private var confirmPurgeAll = false
    @State private var confirmPurgeFiles = false
    @State private var urlText = ""
    @State private var urls: [String] = []
    @State private var isWorking = false
    @State private var resultMessage: String?
    @State private var resultIsError = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("キャッシュをすべてパージ", systemImage: "trash.circle.fill")
                            .font(.headline)
                        Text("このゾーンのキャッシュを全部消します。サイトの表示が一時的に遅くなることがあります。")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("すべてパージ", role: .destructive) { confirmPurgeAll = true }
                            .buttonStyle(.glass)
                            .disabled(isWorking)
                    }
                }
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("URL指定でパージ", systemImage: "link.circle.fill")
                            .font(.headline)
                        HStack {
                            TextField("https://example.com/path", text: $urlText)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                            Button("追加") {
                                let u = urlText.trimmingCharacters(in: .whitespaces)
                                if !u.isEmpty { urls.append(u); urlText = "" }
                            }
                            .buttonStyle(.glass)
                        }
                        ForEach(urls, id: \.self) { url in
                            HStack {
                                Text(url).font(.caption).lineLimit(1)
                                Spacer()
                                Button {
                                    urls.removeAll { $0 == url }
                                } label: { Image(systemName: "xmark.circle.fill") }
                            }
                        }
                        if !urls.isEmpty {
                            Button("指定URLをパージ", role: .destructive) { confirmPurgeFiles = true }
                                .buttonStyle(.glass)
                                .disabled(isWorking)
                        }
                    }
                }
                if isWorking {
                    ProgressView("処理中…").tint(.white)
                }
                if let resultMessage {
                    GlassCard {
                        Label(resultMessage,
                              systemImage: resultIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(resultIsError ? .red : .green)
                    }
                }
            }
            .padding()
        }
        .confirmationDialog("キャッシュをすべてパージしますか？",
                            isPresented: $confirmPurgeAll, titleVisibility: .visible) {
            Button("パージする", role: .destructive) { Task { await purgeAll() } }
            Button("キャンセル", role: .cancel) {}
        }
        .confirmationDialog("指定した \(urls.count) 件のURLをパージしますか？",
                            isPresented: $confirmPurgeFiles, titleVisibility: .visible) {
            Button("パージする", role: .destructive) { Task { await purgeFiles() } }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private func purgeAll() async {
        guard let api = auth.api else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.purgeCacheEverything(zoneId: zone.id)
            resultIsError = false
            resultMessage = "キャッシュをすべてパージしました"
        } catch {
            resultIsError = true
            resultMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func purgeFiles() async {
        guard let api = auth.api else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.purgeCacheFiles(zoneId: zone.id, files: urls)
            resultIsError = false
            resultMessage = "\(urls.count) 件のURLをパージしました"
            urls = []
        } catch {
            resultIsError = true
            resultMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
