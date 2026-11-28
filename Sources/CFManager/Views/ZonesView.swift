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

// MARK: - ゾーン詳細（各セクションへのメニュー一覧）

struct ZoneDetailView: View {
    let zone: CFZone

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(zone.name).font(.title3.bold())
                    Text("ステータス：\(zone.status ?? "—")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("プラン：\(zone.plan?.name ?? "—")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let servers = zone.nameServers, !servers.isEmpty {
                        Text("ネームサーバー：\(servers.joined(separator: ", "))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                menuRow(icon: "network", title: "DNS",
                        subtitle: "レコードの追加・編集・削除、ゾーンファイル") {
                    DNSRecordsView(zone: zone)
                }
                menuRow(icon: "shield", title: "WAF",
                        subtitle: "ルールセットの確認") {
                    WAFRulesView(zone: zone)
                }
                menuRow(icon: "chart.bar", title: "アクセス解析",
                        subtitle: "リクエスト数と User-Agent") {
                    AnalyticsView(zone: zone)
                }
                menuRow(icon: "slider.horizontal.3", title: "基本操作と制御",
                        subtitle: "開発モード・攻撃対応モード・一時停止・キャッシュ") {
                    ZoneActionsView(zone: zone)
                }
            }
        }
        .navigationTitle(zone.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func menuRow<Destination: View>(icon: String, title: String, subtitle: String,
                                            @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Color.cfOrange)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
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
        .navigationTitle("WAF")
        .navigationBarTitleDisplayMode(.inline)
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
        .navigationTitle("アクセス解析")
        .navigationBarTitleDisplayMode(.inline)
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

// MARK: - 基本操作と制御（ドメイン情報 / 各種トグル / DNSSEC / キャッシュパージ）
//
// 各コントロールは独立して読み込み・失敗する。403 の行はその行だけ
// 「権限がありません」で無効化し、画面全体は落とさない。
// トグルの変更は楽観的に反映し、API が失敗したら元の値へ巻き戻してエラーを出す。

struct ZoneActionsView: View {
    @EnvironmentObject var auth: AuthStore
    /// 一時停止の変更を即時反映するため、ゾーンは状態として持つ
    @State private var liveZone: CFZone

    init(zone: CFZone) {
        _liveZone = State(initialValue: zone)
    }

    private var zone: CFZone { liveZone }

    // 制御系の状態（nil = 読み込み前、forbidden = 403 でその行だけ無効）
    @State private var devModeOn: Bool?
    @State private var devForbidden = false
    @State private var devBusy = false
    @State private var underAttackOn: Bool?
    @State private var secForbidden = false
    @State private var secBusy = false
    @State private var pauseBusy = false
    @State private var pauseForbidden = false
    @State private var confirmPause = false
    @State private var dnssecStatus: String?
    @State private var dnssecForbidden = false
    @State private var controlError: String?

    // キャッシュパージ系の状態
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
                // ドメイン情報（ステータス / プラン / ネームサーバー）
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("ドメイン情報", systemImage: "info.circle.fill").font(.headline)
                        HStack {
                            Text("ステータス").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            Text(statusLabel(zone.status))
                                .font(.caption.bold())
                                .foregroundStyle(zone.status == "active" ? .green : .orange)
                        }
                        HStack {
                            Text("プラン").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            Text(zone.plan?.name ?? "—").font(.subheadline)
                        }
                        if let servers = zone.nameServers, !servers.isEmpty {
                            Divider()
                            Text("ネームサーバー").font(.subheadline).foregroundStyle(.secondary)
                            ForEach(servers, id: \.self) { server in
                                Text(server).font(.callout)
                            }
                        }
                    }
                }
                // ドメインの制御（開発モード / 攻撃対応モード / 一時停止 / DNSSEC）
                GlassCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("ドメインの制御", systemImage: "slider.horizontal.3").font(.headline)
                        toggleRow(
                            title: "開発モード",
                            caption: "一時的にキャッシュをバイパス（3時間で自動オフ）",
                            value: devModeOn, forbidden: devForbidden, busy: devBusy,
                            binding: Binding(
                                get: { devModeOn ?? false },
                                set: { newValue in Task { await setDevMode(newValue) } }))
                        Divider()
                        toggleRow(
                            title: "攻撃対応モード",
                            caption: "オフにすると標準の「中」に戻ります",
                            value: underAttackOn, forbidden: secForbidden, busy: secBusy,
                            binding: Binding(
                                get: { underAttackOn ?? false },
                                set: { newValue in Task { await setUnderAttack(newValue) } }))
                        Divider()
                        toggleRow(
                            title: "Cloudflare を一時停止",
                            caption: (zone.paused ?? false)
                                ? "一時停止中：プロキシを迂回しています"
                                : "プロキシは有効です",
                            value: zone.paused ?? false, forbidden: pauseForbidden, busy: pauseBusy,
                            binding: Binding(
                                get: { zone.paused ?? false },
                                set: { newValue in
                                    // 一時停止は影響が大きいので、ON の時だけ確認を挟む
                                    if newValue { confirmPause = true }
                                    else { Task { await setPaused(false) } }
                                }))
                        Divider()
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("DNSSEC").font(.subheadline.bold())
                                Text("状態の表示のみ（変更はできません）")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if dnssecForbidden {
                                Text("権限がありません").font(.caption).foregroundStyle(.secondary)
                            } else if let dnssecStatus {
                                Text(dnssecStatus).font(.subheadline.bold())
                            } else {
                                ProgressView()
                            }
                        }
                    }
                }
                if let controlError {
                    ErrorCard(message: controlError)
                }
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
        .task { await loadControls() }
        .confirmationDialog("Cloudflare を一時停止しますか？",
                            isPresented: $confirmPause, titleVisibility: .visible) {
            Button("一時停止する", role: .destructive) { Task { await setPaused(true) } }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("このドメインのトラフィックはプロキシを迂回します（CDN・WAF・SSL なし）。DNS は引き続き動作します。")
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
        .navigationTitle("基本操作と制御")
        .navigationBarTitleDisplayMode(.inline)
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

    // MARK: 制御系ヘルパー

    private func statusLabel(_ status: String?) -> String {
        switch status {
        case "active": return "アクティブ"
        case "paused": return "一時停止中"
        case "pending": return "保留中"
        case "initializing": return "初期化中"
        case "moved": return "移動済み"
        case "deleted": return "削除済み"
        default: return status ?? "—"
        }
    }

    /// トグル1行分。value が nil（読み込み中）はスピナー、403 はその行だけ無効表示。
    @ViewBuilder
    private func toggleRow(title: String, caption: String?, value: Bool?,
                           forbidden: Bool, busy: Bool, binding: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.bold())
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if forbidden {
                Text("権限がありません").font(.caption).foregroundStyle(.secondary)
            } else if value == nil {
                ProgressView()
            } else {
                Toggle("", isOn: binding)
                    .labelsHidden()
                    .disabled(busy)
                if busy { ProgressView() }
            }
        }
    }

    /// 各コントロールを独立に読み込む（1つの失敗で他を巻き込まない）
    private func loadControls() async {
        guard let api = auth.api else { return }
        do {
            let setting = try await api.fetchZoneSetting(zoneId: zone.id, settingId: "development_mode")
            devModeOn = setting.valueString == "on"
        } catch let error as APIError {
            if error.isForbidden { devForbidden = true } else { devModeOn = false }
        } catch { devModeOn = false }

        do {
            let setting = try await api.fetchZoneSetting(zoneId: zone.id, settingId: "security_level")
            underAttackOn = setting.valueString == "under_attack"
        } catch let error as APIError {
            if error.isForbidden { secForbidden = true } else { underAttackOn = false }
        } catch { underAttackOn = false }

        do {
            let dnssec = try await api.fetchDNSSEC(zoneId: zone.id)
            dnssecStatus = Self.dnssecLabel(dnssec.status)
        } catch let error as APIError {
            if error.isForbidden { dnssecForbidden = true } else { dnssecStatus = "取得できませんでした" }
        } catch { dnssecStatus = "取得できませんでした" }
    }

    private static func dnssecLabel(_ status: String?) -> String {
        switch status {
        case "active": return "有効"
        case "pending": return "保留（有効化待ち）"
        case "disabled", "deactivated": return "無効"
        case "error": return "エラー"
        default: return status ?? "—"
        }
    }

    private func setDevMode(_ on: Bool) async {
        guard let api = auth.api, !devBusy else { return }
        let previous = devModeOn
        devModeOn = on // 楽観的に反映
        devBusy = true
        defer { devBusy = false }
        do {
            let setting = try await api.updateZoneSetting(
                zoneId: zone.id, settingId: "development_mode", value: on ? "on" : "off")
            devModeOn = setting.valueString == "on"
            controlError = nil
        } catch {
            devModeOn = previous // 失敗したら巻き戻す
            controlError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func setUnderAttack(_ on: Bool) async {
        guard let api = auth.api, !secBusy else { return }
        let previous = underAttackOn
        underAttackOn = on // 楽観的に反映
        secBusy = true
        defer { secBusy = false }
        do {
            // OFF は「攻撃対応モード解除」専用の値が無いため、標準の "medium"（中）へ戻す
            let setting = try await api.updateZoneSetting(
                zoneId: zone.id, settingId: "security_level", value: on ? "under_attack" : "medium")
            underAttackOn = setting.valueString == "under_attack"
            controlError = nil
        } catch {
            underAttackOn = previous // 失敗したら巻き戻す
            controlError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func setPaused(_ paused: Bool) async {
        guard let api = auth.api, !pauseBusy else { return }
        let previous = liveZone
        pauseBusy = true
        defer { pauseBusy = false }
        do {
            // API が返した更新後ゾーンで表示を差し替える（巻き戻し用に previous を保持）
            liveZone = try await api.setZonePaused(zoneId: zone.id, paused: paused)
            controlError = nil
        } catch let error as APIError {
            liveZone = previous
            if error.isForbidden { pauseForbidden = true }
            controlError = error.errorDescription
        } catch {
            liveZone = previous
            controlError = error.localizedDescription
        }
    }
}
