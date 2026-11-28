import Foundation

// MARK: - エラー（日本語メッセージ、401/403 を区別）

enum APIError: LocalizedError {
case unauthorized(String) // 401 認証エラー
case forbidden(String) // 403 権限エラー
case http(Int, String)
case network(String)
case decoding(String)

var errorDescription: String? {
switch self {
case .unauthorized(let detail):
return "認証に失敗しました（401）。認証情報が正しいか確認してください。\(detail)"
case .forbidden(let detail):
return "権限がありません（403）。トークンに必要な権限が付いているか確認してください。\(detail)"
case .http(let code, let detail):
return "サーバーエラー（\(code)）。\(detail)"
case .network(let detail):
return "通信に失敗しました。\(detail)"
case .decoding(let detail):
return "レスポンスの読み取りに失敗しました（\(detail)）"
}
}

var isForbidden: Bool {
if case .forbidden = self { return true }
return false
}
}

// MARK: - Cloudflare API クライアント
// 端末から https://api.cloudflare.com/client/v4 へ直接通信する。
// 認証ヘッダーは絶対にログ出力しない（このファイルに print は無い）。
//
// 一覧系は必ず全ページ取得する。1ページ目だけで打ち切ると
// 「ゾーン（ドメイン）が1つしか見えない」欠陥になる（他社製アプリの実例）。
// fetchAllPages が result_info.total_pages を最後まで追う。

final class CloudflareAPI {
let credentials: Credentials
private let session: URLSession
private let base = "https://api.cloudflare.com/client/v4"

init(credentials: Credentials) {
self.credentials = credentials
let config = URLSessionConfiguration.ephemeral // キャッシュに認証付きレスポンスを残さない
config.requestCachePolicy = .reloadIgnoringLocalCacheData
self.session = URLSession(configuration: config)
}

// MARK: リクエスト組み立て

private func makeRequest(method: String, path: String, body: Data? = nil) -> URLRequest {
var req = URLRequest(url: URL(string: base + path)!)
req.httpMethod = method
req.setValue("application/json", forHTTPHeaderField: "Content-Type")
switch credentials.method {
case .token:
req.setValue("Bearer \(credentials.token ?? "")", forHTTPHeaderField: "Authorization")
case .global:
req.setValue(credentials.email ?? "", forHTTPHeaderField: "X-Auth-Email")
req.setValue(credentials.apiKey ?? "", forHTTPHeaderField: "X-Auth-Key")
}
req.httpBody = body
return req
}

private func send(_ req: URLRequest) async throws -> Data {
let data: Data
let response: URLResponse
do {
(data, response) = try await session.data(for: req)
} catch {
throw APIError.network(error.localizedDescription)
}
guard let http = response as? HTTPURLResponse else {
throw APIError.network("応答がありませんでした")
}
if !(200...299).contains(http.statusCode) {
let detail = Self.errorDetail(from: data)
switch http.statusCode {
case 401: throw APIError.unauthorized(detail)
case 403: throw APIError.forbidden(detail)
default: throw APIError.http(http.statusCode, detail)
}
}
return data
}

private static func errorDetail(from data: Data) -> String {
guard let decoded = try? JSONDecoder().decode(CFResponse<EmptyResult>.self, from: data),
let first = decoded.errors.first, let message = first.message else { return ""}
return message
}

private struct EmptyResult: Decodable {}

private func decode<T: Decodable>(_ data: Data) throws -> CFResponse<T> {
let decoded: CFResponse<T>
do {
decoded = try JSONDecoder().decode(CFResponse<T>.self, from: data)
} catch {
let detail = String(error.localizedDescription.prefix(120))
throw APIError.decoding(detail)
}
if !decoded.success {
throw APIError.http(0, decoded.errors.first?.message ?? "不明なエラー")
}
return decoded
}

private func get<T: Decodable>(_ path: String) async throws -> T {
let data = try await send(makeRequest(method: "GET", path: path))
let decoded: CFResponse<T> = try decode(data)
guard let result = decoded.result else { throw APIError.decoding("result が空です")}
return result
}

private func post<T: Decodable>(_ path: String, jsonObject: Any) async throws -> T {
let body = try JSONSerialization.data(withJSONObject: jsonObject)
let data = try await send(makeRequest(method: "POST", path: path, body: body))
let decoded: CFResponse<T> = try decode(data)
guard let result = decoded.result else { throw APIError.decoding("result が空です")}
return result
}

private func put<T: Decodable>(_ path: String, jsonObject: Any) async throws -> T {
let body = try JSONSerialization.data(withJSONObject: jsonObject)
let data = try await send(makeRequest(method: "PUT", path: path, body: body))
let decoded: CFResponse<T> = try decode(data)
guard let result = decoded.result else { throw APIError.decoding("result が空です")}
return result
}

private func patch<T: Decodable>(_ path: String, jsonObject: Any) async throws -> T {
let body = try JSONSerialization.data(withJSONObject: jsonObject)
let data = try await send(makeRequest(method: "PATCH", path: path, body: body))
let decoded: CFResponse<T> = try decode(data)
guard let result = decoded.result else { throw APIError.decoding("result が空です")}
return result
}

private func delete(_ path: String) async throws {
let data = try await send(makeRequest(method: "DELETE", path: path))
let _: CFResponse<CFDeleteResult> = try decode(data)
}

// MARK: 全ページ取得（このアプリの正確性要件）

/// path に?page=N&per_page=M を付けて total_pages まで全件取る。
/// 戻り値の totalCount は API が申告した総件数（result_info.total_count）。
private func fetchAllPages<T: Decodable>(_ path: String, perPage: Int = 100)
async throws -> (items: [T], totalCount: Int?)
{
var all: [T] = []
var page = 1
var totalPages = 1
var totalCount: Int? = nil
repeat {
let separator = path.contains("?") ? "&" : "?"
let data = try await send(makeRequest(
method: "GET",
path: "\(path)\(separator)page=\(page)&per_page=\(perPage)"))
let decoded: CFResponse<[T]> = try decode(data)
guard let result = decoded.result else { throw APIError.decoding("result が空です")}
all.append(contentsOf: result)
if let info = decoded.result_info {
totalPages = info.total_pages ?? page
totalCount = info.total_count ?? totalCount
} else {
totalPages = page // result_info が無ければ1ページで終わり
}
page += 1
} while page <= totalPages
return (all, totalCount)
}

// MARK: 認証の検証（セットアップ時に保存前に呼ぶ）

/// Token => GET /user/tokens/verify / Global => GET /user
static func verify(credentials: Credentials) async throws {
let api = CloudflareAPI(credentials: credentials)
switch credentials.method {
case .token:
let _: TokenVerifyResult = try await api.get("/user/tokens/verify")
case .global:
let _: UserResult = try await api.get("/user")
}
}

private struct TokenVerifyResult: Decodable { let status: String?}
private struct UserResult: Decodable { let id: String?; let email: String?}

// MARK: アカウント / ゾーン（全ページ・全アカウント前提）

/// JSONSerialization ベースの全ページ取得。エンベロープを辞書として防御的に読むので、
/// Decodable の型不一致で一覧全体が落ちることがない（ゾーン/アカウント専用）。
private func fetchAllPagesRaw(_ path: String, perPage: Int)
async throws -> (items: [[String: Any]], totalCount: Int?)
{
var all: [[String: Any]] = []
var page = 1
var totalPages = 1
var totalCount: Int? = nil
repeat {
let separator = path.contains("?") ? "&" : "?"
let data = try await send(makeRequest(
method: "GET",
path: "\(path)\(separator)page=\(page)&per_page=\(perPage)"))
guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
throw APIError.decoding("JSON として読み取れませんでした")
}
if let success = root["success"] as? Bool, !success {
let message = ((root["errors"] as? [[String: Any]])?.first?["message"] as? String)
?? "不明なエラー"
throw APIError.http(0, message)
}
let result = root["result"] as? [[String: Any]] ?? []
all.append(contentsOf: result)
if let info = root["result_info"] as? [String: Any] {
totalPages = info["total_pages"] as? Int ?? page
totalCount = info["total_count"] as? Int ?? totalCount
} else {
totalPages = page // result_info が無ければ1ページで終わり
}
page += 1
} while page <= totalPages
return (all, totalCount)
}

func fetchAccounts() async throws -> [CFAccount] {
let result = try await fetchAllPagesRaw("/accounts", perPage: 50)
return result.items.compactMap { dict in
guard let id = dict["id"] as? String,
let name = dict["name"] as? String else { return nil }
return CFAccount(id: id, name: name, type: dict["type"] as? String)
}
}

/// 全ゾーンと API 申告の総件数。ゾーン一覧は全ページ取得する
func fetchZones() async throws -> (zones: [CFZone], totalCount: Int?) {
let result = try await fetchAllPagesRaw("/zones", perPage: 50)
let zones = result.items.compactMap { dict -> CFZone? in
guard let id = dict["id"] as? String,
let name = dict["name"] as? String else { return nil }
let nameServers = (dict["name_servers"] as? [Any])?.compactMap { $0 as? String }
var plan: CFZonePlan? = nil
if let planDict = dict["plan"] as? [String: Any] {
plan = CFZonePlan(name: planDict["name"] as? String)
}
return CFZone(
id: id, name: name,
status: dict["status"] as? String,
type: dict["type"] as? String,
paused: dict["paused"] as? Bool,
nameServers: nameServers,
plan: plan)
}
return (zones, result.totalCount)
}

// MARK: 監査ログ（最近のアクティビティ）

/// アカウントの監査ログ先頭ページ（per_page=20）。権限によっては 403 になるため、
/// 呼び出し側（概要画面）で失敗を握りつぶしてセクションごと隠す前提。
/// 並びは信用せず、画面側で日時降順に並べ直す。
func fetchAuditLogs(accountId: String) async throws -> [CFAuditLog] {
let logs: [CFAuditLog] = try await get("/accounts/\(accountId)/audit_logs?per_page=20&page=1")
return logs
}

// MARK: Workers / カスタムドメイン（アカウント単位。画面側で全アカウント集約）

func fetchWorkers(accountId: String) async throws -> [CFWorkerScript] {
try await fetchAllPages("/accounts/\(accountId)/workers/scripts", perPage: 100).items
}

func fetchWorkerSettings(accountId: String, scriptName: String) async throws -> CFWorkerSettings {
let name = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
return try await get("/accounts/\(accountId)/workers/scripts/\(name)/settings")
}

func fetchCustomDomains(accountId: String) async throws -> [CFCustomDomain] {
try await fetchAllPages("/accounts/\(accountId)/workers/domains", perPage: 100).items
}

// MARK: DNS（全ページ取得 + CRUD）

func fetchDNSRecords(zoneId: String) async throws -> [CFDNSRecord] {
try await fetchAllPages("/zones/\(zoneId)/dns_records", perPage: 100).items
}

func createDNSRecord(zoneId: String, payload: [String: Any]) async throws -> CFDNSRecord {
try await post("/zones/\(zoneId)/dns_records", jsonObject: payload)
}

func updateDNSRecord(zoneId: String, recordId: String, payload: [String: Any]) async throws -> CFDNSRecord {
try await put("/zones/\(zoneId)/dns_records/\(recordId)", jsonObject: payload)
}

func deleteDNSRecord(zoneId: String, recordId: String) async throws {
try await delete("/zones/\(zoneId)/dns_records/\(recordId)")
}

// MARK: DNS ゾーンファイルのインポート / エクスポート

/// エクスポートは JSON エンベロープではなく BIND 形式の平文がそのまま返る。
/// エラー時（4xx）は send() が JSON の errors を拾って日本語エラーに変換する。
func exportDNSRecords(zoneId: String) async throws -> String {
let data = try await send(makeRequest(method: "GET", path: "/zones/\(zoneId)/dns_records/export"))
guard let text = String(data: data, encoding: .utf8) else { throw APIError.decoding("テキストとして読み取れませんでした") }
return text
}

private struct DNSImportResult: Decodable {
let recsAdded: Int?
let totalRecordsAdded: Int?

enum CodingKeys: String, CodingKey {
case recsAdded = "recs_added"
case totalRecordsAdded = "total_records_added"
}
}

/// インポートは multipart/form-data でファイルフィールド名 `file` を送る。
/// 戻り値は追加された件数（API が返さない場合は nil）。
func importDNSRecords(zoneId: String, fileData: Data, filename: String) async throws -> Int? {
let boundary = "----CFManagerBoundary\(UUID().uuidString)"
var req = makeRequest(method: "POST", path: "/zones/\(zoneId)/dns_records/import")
req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
var body = Data()
body.append("--\(boundary)\r\n".data(using: .utf8)!)
body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
body.append("Content-Type: text/plain\r\n\r\n".data(using: .utf8)!)
body.append(fileData)
body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
req.httpBody = body
let data = try await send(req)
let decoded: CFResponse<DNSImportResult> = try decode(data)
guard let result = decoded.result else { throw APIError.decoding("result が空です") }
return (result.recsAdded ?? result.totalRecordsAdded)
}

// MARK: ゾーン設定 / 制御（開発モード・攻撃対応モード・一時停止・DNSSEC）

/// ゾーン設定を1つ読む（development_mode / security_level など）。
/// 403 は呼び出し側でその行だけ「権限がありません」と表示する前提。
func fetchZoneSetting(zoneId: String, settingId: String) async throws -> CFZoneSetting {
try await get("/zones/\(zoneId)/settings/\(settingId)")
}

/// ゾーン設定を1つ変更する（value は "on"/"off"、security_level なら "under_attack"/"medium" など）
func updateZoneSetting(zoneId: String, settingId: String, value: String) async throws -> CFZoneSetting {
try await patch("/zones/\(zoneId)/settings/\(settingId)", jsonObject: ["value": value])
}

/// Cloudflare の一時停止 / 再開。更新後のゾーンを返すので画面側はそのまま差し替える。
func setZonePaused(zoneId: String, paused: Bool) async throws -> CFZone {
try await patch("/zones/\(zoneId)", jsonObject: ["paused": paused])
}

/// DNSSEC の状態を読むだけ（有効化・無効化は v0.1 では扱わない）
func fetchDNSSEC(zoneId: String) async throws -> CFDNSSEC {
try await get("/zones/\(zoneId)/dnssec")
}

// MARK: キャッシュパージ

func purgeCacheEverything(zoneId: String) async throws {
let _: CFPurgeResult = try await post(
"/zones/\(zoneId)/purge_cache", jsonObject: ["purge_everything": true])
}

func purgeCacheFiles(zoneId: String, files: [String]) async throws {
let _: CFPurgeResult = try await post(
"/zones/\(zoneId)/purge_cache", jsonObject: ["files": files])
}

// MARK: WAF（読み取り専用）

/// 403 は呼び出し側で「権限がありません」と表示する
func fetchWAFRules(zoneId: String) async throws -> [CFWAFRule] {
let rulesets: [CFRuleset] = try await get("/zones/\(zoneId)/rulesets")
guard let target = rulesets.first(where: { $0.phase == "http_request_firewall_custom"}) else {
return []
}
let detail: CFRulesetDetail = try await get("/zones/\(zoneId)/rulesets/\(target.id)")
return detail.rules ?? []
}

// MARK: Analytics（GraphQL、防御的にパース。失敗したら nil）

/// 直近 days 日の合計リクエスト数と UA 上位。失敗時は nil を返し、画面側でフォールバック表示する
func fetchAnalytics(zoneId: String, days: Int) async -> AnalyticsSummary? {
let until = Date()
let since = until.addingTimeInterval(-Double(days) * 24 * 3600)
let fmt = ISO8601DateFormatter()
fmt.formatOptions = [.withInternetDateTime]
let sinceStr = fmt.string(from: since)
let untilStr = fmt.string(from: until)

let query = """
query($zoneTag: String!, $since: Time!, $until: Time!) {
viewer {
zones(filter: { zoneTag: $zoneTag}) {
totals: httpRequestsAdaptiveGroups(limit: 1, filter: { datetime_geq: $since, datetime_lt: $until}) { count}
topUA: httpRequestsAdaptiveGroups(limit: 10, orderBy: [count_DESC], filter: { datetime_geq: $since, datetime_lt: $until}) {
count
dimensions { userAgent}
}
}
}
}
"""
let payload: [String: Any] = [
"query": query,
"variables": ["zoneTag": zoneId, "since": sinceStr, "until": untilStr],
]
guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil}
var req = makeRequest(method: "POST", path: "/graphql")
req.httpBody = body
guard let data = try? await send(req),
let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
let dataObj = root["data"] as? [String: Any],
let viewer = dataObj["viewer"] as? [String: Any],
let zones = viewer["zones"] as? [[String: Any]],
let zone = zones.first else { return nil}

let total = (zone["totals"] as? [[String: Any]])?.first?["count"] as? Int ?? 0
var uas: [UAStat] = []
for group in (zone["topUA"] as? [[String: Any]] ?? []) {
let count = group["count"] as? Int ?? 0
let dims = group["dimensions"] as? [String: Any]
let ua = (dims?["userAgent"] as? String) ?? "(不明)"
if !ua.isEmpty { uas.append(UAStat(userAgent: ua, count: count)) }
}
return AnalyticsSummary(totalRequests: total, topUserAgents: uas)
}
}
