import SwiftUI

/// DNS レコード一覧（全ページ取得）＋検索・タイプ絞り込み・追加/編集/削除
struct DNSRecordsView: View {
    @EnvironmentObject var auth: AuthStore
    let zone: CFZone
    @State private var records: [CFDNSRecord] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var typeFilter: String? = nil
    @State private var editingRecord: CFDNSRecord?
    @State private var showingCreate = false
    @State private var deletingRecord: CFDNSRecord?
    @State private var actionError: String?

    static let types = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SRV", "CAA", "PTR"]

    private var filtered: [CFDNSRecord] {
        records.filter { record in
            (typeFilter == nil || record.type == typeFilter)
                && (searchText.isEmpty
                    || record.name.localizedCaseInsensitiveContains(searchText)
                    || record.contentDisplay.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            if isLoading {
                ProgressView("読み込み中…").tint(.white).padding(.top, 32)
            } else if let errorMessage {
                ErrorCard(message: errorMessage).padding()
            } else if filtered.isEmpty {
                Text(records.isEmpty ? "レコードがありません" : "条件に合うレコードがありません")
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.top, 32)
            } else {
                List {
                    ForEach(filtered) { record in
                        recordRow(record)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    deletingRecord = record
                                } label: { Label("削除", systemImage: "trash") }
                                Button {
                                    editingRecord = record
                                } label: { Label("編集", systemImage: "pencil") }
                                    .tint(.blue)
                            }
                            .listRowBackground(Color.white.opacity(0.08))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { await load() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingCreate = true } label: {
                    Label("追加", systemImage: "plus")
                }
                .buttonStyle(.glass)
            }
        }
        .sheet(isPresented: $showingCreate) {
            DNSRecordFormView(zone: zone, record: nil) { Task { await load() } }
        }
        .sheet(item: $editingRecord) { record in
            DNSRecordFormView(zone: zone, record: record) { Task { await load() } }
        }
        .confirmationDialog(
            "このレコードを削除しますか？",
            isPresented: Binding(get: { deletingRecord != nil },
                                 set: { if !$0 { deletingRecord = nil } }),
            titleVisibility: .visible
        ) {
            Button("削除する", role: .destructive) {
                if let record = deletingRecord {
                    Task { await delete(record) }
                }
                deletingRecord = nil
            }
            Button("キャンセル", role: .cancel) { deletingRecord = nil }
        } message: {
            if let record = deletingRecord {
                Text("\(record.type) \(record.name) → \(record.contentDisplay)\n削除すると元に戻せません。")
            }
        }
        .alert("エラー", isPresented: Binding(get: { actionError != nil },
                                              set: { if !$0 { actionError = nil } })) {
            Button("OK") { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .task { await load() }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            Menu {
                Button("すべてのタイプ") { typeFilter = nil }
                ForEach(Self.types, id: \.self) { type in
                    Button(type) { typeFilter = type }
                }
            } label: {
                Label(typeFilter ?? "タイプ", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline)
            }
            .buttonStyle(.glass)
            TextField("名前・内容で検索", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func recordRow(_ record: CFDNSRecord) -> some View {
        HStack(spacing: 10) {
            // プロキシ状態（オレンジの雲 = プロキシ中）
            Image(systemName: (record.proxied ?? false) ? "cloud.fill" : "cloud")
                .foregroundStyle((record.proxied ?? false) ? .orange : .gray)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(record.type)
                        .font(.caption.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.white.opacity(0.15), in: Capsule())
                    Text(record.name).font(.subheadline.bold()).lineLimit(1)
                }
                Text(record.contentDisplay)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing: 8) {
                    Text("TTL：\(record.ttlDisplay)")
                    if let priority = record.priority { Text("優先度：\(priority)") }
                    if let comment = record.comment, !comment.isEmpty { Text(comment).lineLimit(1) }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editingRecord = record }
    }

    private func load() async {
        guard let api = auth.api else { return }
        isLoading = true
        errorMessage = nil
        do {
            records = try await api.fetchDNSRecords(zoneId: zone.id) // 全ページ取得
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    private func delete(_ record: CFDNSRecord) async {
        guard let api = auth.api else { return }
        do {
            try await api.deleteDNSRecord(zoneId: zone.id, recordId: record.id)
            records.removeAll { $0.id == record.id }
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - 追加 / 編集フォーム

struct DNSRecordFormView: View {
    @EnvironmentObject var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    let zone: CFZone
    let record: CFDNSRecord? // nil = 新規作成
    let onSaved: () -> Void

    @State private var type: String
    @State private var name: String
    @State private var content: String
    @State private var ttl: Int
    @State private var proxied: Bool
    @State private var priority: String
    @State private var comment: String
    // SRV 用
    @State private var srvService: String
    @State private var srvProto: String
    @State private var srvWeight: String
    @State private var srvPort: String
    @State private var srvTarget: String
    // CAA 用
    @State private var caaFlags: String
    @State private var caaTag: String
    @State private var caaValue: String

    @State private var isSaving = false
    @State private var errorMessage: String?

    private struct TTLOption: Identifiable {
        let label: String
        let value: Int
        var id: Int { value }
    }

    private static let ttlOptions: [TTLOption] = [
        .init(label: "自動", value: 1), .init(label: "60秒", value: 60),
        .init(label: "2分", value: 120), .init(label: "5分", value: 300),
        .init(label: "10分", value: 600), .init(label: "30分", value: 1800),
        .init(label: "1時間", value: 3600), .init(label: "2時間", value: 7200),
        .init(label: "5時間", value: 18000), .init(label: "12時間", value: 43200),
        .init(label: "1日", value: 86400),
    ]

    init(zone: CFZone, record: CFDNSRecord?, onSaved: @escaping () -> Void) {
        self.zone = zone
        self.record = record
        self.onSaved = onSaved
        _type = State(initialValue: record?.type ?? "A")
        _name = State(initialValue: record?.name ?? "")
        _content = State(initialValue: record?.content ?? "")
        _ttl = State(initialValue: record?.ttl ?? 1)
        _proxied = State(initialValue: record?.proxied ?? false)
        _priority = State(initialValue: record?.priority.map(String.init) ?? "10")
        _comment = State(initialValue: record?.comment ?? "")
        _srvService = State(initialValue: record?.data?.service ?? "_sip")
        _srvProto = State(initialValue: record?.data?.proto ?? "_tcp")
        _srvWeight = State(initialValue: record?.data?.weight.map(String.init) ?? "1")
        _srvPort = State(initialValue: record?.data?.port.map(String.init) ?? "")
        _srvTarget = State(initialValue: record?.data?.target ?? "")
        _caaFlags = State(initialValue: record?.data?.flags.map(String.init) ?? "0")
        _caaTag = State(initialValue: record?.data?.tag ?? "issue")
        _caaValue = State(initialValue: record?.data?.value ?? "")
        if let p = record?.data?.priority { _priority = State(initialValue: "\(p)") }
    }

    private var canProxy: Bool { ["A", "AAAA", "CNAME"].contains(type) }
    private var usesPriority: Bool { type == "MX" || type == "SRV" }

    var body: some View {
        NavigationStack {
            Form {
                Section("レコード") {
                    if record == nil {
                        Picker("タイプ", selection: $type) {
                            ForEach(DNSRecordsView.types, id: \.self) { Text($0).tag($0) }
                        }
                    } else {
                        LabeledContent("タイプ", value: type)
                    }
                    TextField("名前（例：www、@はゾーン名）", text: $name)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if type == "SRV" {
                        TextField("サービス（例：_sip）", text: $srvService)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        TextField("プロトコル（例：_tcp）", text: $srvProto)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        TextField("ターゲット", text: $srvTarget)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        TextField("ポート", text: $srvPort)
                            .keyboardType(.numberPad)
                        TextField("重み", text: $srvWeight)
                            .keyboardType(.numberPad)
                    } else if type == "CAA" {
                        TextField("フラグ（通常 0）", text: $caaFlags)
                            .keyboardType(.numberPad)
                        Picker("タグ", selection: $caaTag) {
                            Text("issue").tag("issue")
                            Text("issuewild").tag("issuewild")
                            Text("iodef").tag("iodef")
                        }
                        TextField("値（例：letsencrypt.org）", text: $caaValue)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                    } else {
                        TextField(contentLabel, text: $content)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    if usesPriority {
                        TextField("優先度", text: $priority)
                            .keyboardType(.numberPad)
                    }
                }
                Section("オプション") {
                    Picker("TTL", selection: $ttl) {
                        ForEach(Self.ttlOptions) { Text($0.label).tag($0.value) }
                    }
                    .disabled(proxied) // プロキシ中は TTL 自動固定
                    if canProxy {
                        Toggle("プロキシ（オレンジの雲）", isOn: $proxied)
                    }
                    TextField("コメント（任意）", text: $comment)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red).font(.subheadline)
                    }
                }
            }
            .navigationTitle(record == nil ? "レコード追加" : "レコード編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "保存中…" : "保存") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }

    private var contentLabel: String {
        switch type {
        case "A": return "IPv4 アドレス"
        case "AAAA": return "IPv6 アドレス"
        case "CNAME": return "ターゲット（ホスト名）"
        case "MX": return "メールサーバー"
        case "TXT": return "テキスト内容"
        case "NS": return "ネームサーバー"
        case "PTR": return "ホスト名"
        default: return "内容"
        }
    }

    private func buildPayload() -> [String: Any] {
        var payload: [String: Any] = ["type": type, "name": name.trimmingCharacters(in: .whitespaces)]
        if type == "SRV" {
            var data: [String: Any] = [
                "service": srvService, "proto": srvProto,
                "name": name.trimmingCharacters(in: .whitespaces),
                "weight": Int(srvWeight) ?? 1,
                "port": Int(srvPort) ?? 0,
                "target": srvTarget.trimmingCharacters(in: .whitespaces),
            ]
            if let p = Int(priority) { data["priority"] = p }
            payload["data"] = data
            payload["ttl"] = ttl
        } else if type == "CAA" {
            payload["data"] = [
                "flags": Int(caaFlags) ?? 0,
                "tag": caaTag,
                "value": caaValue.trimmingCharacters(in: .whitespaces),
            ]
            payload["ttl"] = ttl
        } else {
            payload["content"] = content.trimmingCharacters(in: .whitespaces)
            payload["ttl"] = proxied ? 1 : ttl
            if canProxy { payload["proxied"] = proxied }
            if type == "MX", let p = Int(priority) { payload["priority"] = p }
        }
        let trimmedComment = comment.trimmingCharacters(in: .whitespaces)
        if !trimmedComment.isEmpty { payload["comment"] = trimmedComment }
        return payload
    }

    private func save() async {
        guard let api = auth.api else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let payload = buildPayload()
            if let record {
                _ = try await api.updateDNSRecord(zoneId: zone.id, recordId: record.id, payload: payload)
            } else {
                _ = try await api.createDNSRecord(zoneId: zone.id, payload: payload)
            }
            onSaved()
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
