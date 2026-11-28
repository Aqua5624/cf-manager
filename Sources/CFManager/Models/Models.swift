import Foundation

// MARK: - Cloudflare API 共通レスポンス

struct CFErrorBody: Decodable {
    let code: Int?
    let message: String?
}

/// ページネーション情報。ゾーン等の「全件取得」には必須
/// （1ページ目だけ読むと「ドメインが1つしか見えない」欠陥になる）
struct CFResultInfo: Decodable {
    let page: Int?
    let per_page: Int?
    let total_pages: Int?
    let total_count: Int?
    let count: Int?
}

struct CFResponse<T: Decodable>: Decodable {
    let success: Bool
    let errors: [CFErrorBody]
    let result: T?
    let result_info: CFResultInfo?
}

// MARK: - アカウント / ゾーン

struct CFAccount: Decodable, Identifiable {
    let id: String
    let name: String
    let type: String?

    /// JSONSerialization からの手動マッピング用（CloudflareAPI.fetchAccounts）
    init(id: String, name: String, type: String?) {
        self.id = id
        self.name = name
        self.type = type
    }
}

struct CFZonePlan: Decodable {
    let name: String?

    init(name: String?) {
        self.name = name
    }
}

struct CFZone: Decodable, Identifiable {
    let id: String
    let name: String
    let status: String?
    let type: String?
    /// Cloudflare のプロキシ一時停止（true = トラフィックがプロキシを迂回）
    let paused: Bool?
    let nameServers: [String]?
    let plan: CFZonePlan?

    enum CodingKeys: String, CodingKey {
        case id, name, status, type, paused, plan
        case nameServers = "name_servers"
    }

    /// JSONSerialization からの手動マッピング用（CloudflareAPI.fetchZones）
    init(id: String, name: String, status: String?, type: String?,
         paused: Bool?, nameServers: [String]?, plan: CFZonePlan?) {
        self.id = id
        self.name = name
        self.status = status
        self.type = type
        self.paused = paused
        self.nameServers = nameServers
        self.plan = plan
    }
}

// MARK: - ゾーン設定（開発モード / 攻撃対応モードなど）

/// GET/PATCH /zones/{id}/settings/{setting_id} の result。
/// value は設定によって文字列・数値・真偽値のどれかになるので防御的に文字列化する。
struct CFZoneSetting: Decodable {
    let id: String?
    let valueString: String?

    private enum CodingKeys: String, CodingKey { case id, value }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        if let s = try? c.decode(String.self, forKey: .value) {
            valueString = s
        } else if let b = try? c.decode(Bool.self, forKey: .value) {
            valueString = b ? "on" : "off"
        } else if let n = try? c.decode(Double.self, forKey: .value) {
            valueString = String(n)
        } else {
            valueString = nil
        }
    }
}

/// GET /zones/{id}/dnssec の result（表示用に status だけ拾う）
struct CFDNSSEC: Decodable {
    let status: String?
}

// MARK: - Workers

struct CFWorkerScript: Decodable, Identifiable {
    let id: String
    let created_on: String?
    let modified_on: String?
    let compatibility_date: String?
    let usage_model: String?
    let handlers: [String]?
}

struct CFBinding: Decodable {
    let type: String?
    let name: String?
    // バインディングは種類ごとに形が違うので、未知のキーは無視する
}

struct CFObservability: Decodable {
    let enabled: Bool?
    let logsEnabled: Bool?

    enum CodingKeys: String, CodingKey {
        case enabled
        case logs
    }
    private struct LogsBox: Decodable { let enabled: Bool? }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled)
        logsEnabled = try c.decodeIfPresent(LogsBox.self, forKey: .logs)?.enabled
    }
}

struct CFWorkerSettings: Decodable {
    let compatibility_date: String?
    let usage_model: String?
    let bindings: [CFBinding]?
    let observability: CFObservability?
}

// MARK: - カスタムドメイン

struct CFCustomDomain: Decodable, Identifiable {
    let id: String
    let hostname: String
    let service: String?
    let zone_name: String?
    let zone_id: String?
    let enabled: Bool?
}

// MARK: - DNS レコード

struct CFDNSData: Decodable {
    // SRV / CAA などで使う data オブジェクト（表示用に主要キーだけ拾う）
    let target: String?
    let priority: Int?
    let weight: Int?
    let port: Int?
    let service: String?
    let proto: String?
    let name: String?
    let flags: Int?
    let tag: String?
    let value: String?
}

struct CFDNSRecord: Decodable, Identifiable {
    let id: String
    let type: String
    let name: String
    let content: String?
    let ttl: Int?
    let proxied: Bool?
    let proxiable: Bool?
    let priority: Int?
    let comment: String?
    let data: CFDNSData?
    let created_on: String?
    let modified_on: String?

    var ttlDisplay: String {
        guard let ttl else { return "—" }
        return ttl == 1 ? "自動" : "\(ttl)秒"
    }

    /// 一覧表示用（content が無いタイプは data から組み立てる）
    var contentDisplay: String {
        if let content, !content.isEmpty { return content }
        if let d = data {
            if let target = d.target {
                var parts: [String] = []
                if let priority = d.priority { parts.append("\(priority)") }
                if let weight = d.weight { parts.append("\(weight)") }
                if let port = d.port { parts.append("\(port)") }
                parts.append(target)
                return parts.joined(separator: " ")
            }
            if let value = d.value { return "\(d.flags ?? 0) \(d.tag ?? "") \(value)" }
        }
        return "—"
    }
}

struct CFDeleteResult: Decodable {
    let id: String?
}

struct CFPurgeResult: Decodable {
    let id: String?
}

// MARK: - WAF ルールセット / ルール

struct CFRuleset: Decodable, Identifiable {
    let id: String
    let name: String?
    let phase: String?
    let kind: String?
}

struct CFWAFRule: Decodable, Identifiable {
    let id: String
    let description: String?
    let action: String?
    let enabled: Bool?
    let expression: String?
}

struct CFRulesetDetail: Decodable {
    let id: String
    let rules: [CFWAFRule]?
}

// MARK: - Analytics

struct UAStat: Identifiable {
    let userAgent: String
    let count: Int
    var id: String { userAgent }
}

struct AnalyticsSummary {
    let totalRequests: Int
    let topUserAgents: [UAStat]
}

// MARK: - 監査ログ（最近のアクティビティ）

/// アカウント監査ログ1件。API の版によって形が揺れるので防御的にパースする。
/// - action は {type, description} オブジェクト、または文字列のことがある
/// - 成功可否はトップレベルの success、または result.success に入ることがある
/// - 日時は when / timestamp / created_at のどれか
struct CFAuditLog: Decodable, Identifiable {
    let id: String
    let actionDescription: String?
    let actionType: String?
    let resourceType: String?
    let actorEmail: String?
    let whenISO: String?
    let succeeded: Bool?

    /// 一覧の見出し（例：Rulesets Update のような説明文を優先）
    var displayTitle: String {
        if let actionDescription, !actionDescription.isEmpty { return actionDescription }
        if let actionType, !actionType.isEmpty { return actionType }
        return "アクティビティ"
    }

    var date: Date? { DateDisplay.parse(whenISO) }

    private struct ActionBox: Decodable {
        let type: String?
        let description: String?
    }
    private struct ActorBox: Decodable {
        let email: String?
    }
    private struct ResourceBox: Decodable {
        let type: String?
    }
    private struct ResultBox: Decodable {
        let success: Bool?
    }

    private enum CodingKeys: String, CodingKey {
        case id, action, actor, resource, success, result
        case when, timestamp, created_at
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .id) {
            id = s
        } else if let n = try? c.decode(Int.self, forKey: .id) {
            id = String(n)
        } else {
            id = UUID().uuidString
        }
        if let box = try? c.decode(ActionBox.self, forKey: .action) {
            actionDescription = box.description
            actionType = box.type
        } else {
            actionDescription = nil
            actionType = try? c.decode(String.self, forKey: .action)
        }
        if let box = try? c.decode(ActorBox.self, forKey: .actor) {
            actorEmail = box.email
        } else {
            actorEmail = try? c.decode(String.self, forKey: .actor)
        }
        if let box = try? c.decode(ResourceBox.self, forKey: .resource) {
            resourceType = box.type
        } else {
            resourceType = try? c.decode(String.self, forKey: .resource)
        }
        if let top = try? c.decode(Bool.self, forKey: .success) {
            succeeded = top
        } else {
            succeeded = (try? c.decode(ResultBox.self, forKey: .result))?.success
        }
        whenISO = (try? c.decode(String.self, forKey: .when))
            ?? (try? c.decode(String.self, forKey: .timestamp))
            ?? (try? c.decode(String.self, forKey: .created_at))
    }
}

// MARK: - 日付表示ヘルパー

enum DateDisplay {
    private static let parser: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let parserPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let display: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    static func parse(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        return parser.date(from: iso) ?? parserPlain.date(from: iso)
    }

    static func format(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "—" }
        if let d = parse(iso) {
            return display.string(from: d)
        }
        return iso
    }
}
