import Foundation
import LocalAuthentication

// MARK: - 端末認証（Face ID / パスコード）

enum BiometricGate {
    /// .deviceOwnerAuthentication = 生体認証、ダメなら端末パスコードにフォールバック
    static func authenticate(reason: String = "CF Manager のロックを解除します") async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // パスコード未設定などの場合は通さない（認証情報が素通しになるため）
            return false
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

// MARK: - 認証状態の管理

@MainActor
final class AuthStore: ObservableObject {
    enum Phase {
        case loading   // Keychain 確認中
        case setup     // 認証情報なし → セットアップ画面
        case locked    // 認証情報あり・未認証
        case unlocked  // 認証済み
    }

    @Published var phase: Phase = .loading
    /// 認証後にだけメモリへ載る。ロック中は nil
    private(set) var credentials: Credentials?
    private var backgroundedAt: Date?

    var api: CloudflareAPI? {
        guard phase == .unlocked, let credentials else { return nil }
        return CloudflareAPI(credentials: credentials)
    }

    var authMethod: AuthMethod? { credentials?.method ?? KeychainStore.load()?.method }

    func bootstrap() {
        phase = KeychainStore.hasCredentials ? .locked : .setup
    }

    func unlock() async {
        guard KeychainStore.hasCredentials else { phase = .setup; return }
        if await BiometricGate.authenticate() {
            credentials = KeychainStore.load()
            phase = credentials != nil ? .unlocked : .setup
        } else {
            phase = .locked
        }
    }

    /// セットアップ完了時（検証済みの認証情報が保存された直後）
    func completeSetup(with credentials: Credentials) {
        self.credentials = credentials
        phase = .unlocked
    }

    func lock() {
        credentials = nil
        if phase == .unlocked { phase = .locked }
    }

    /// 認証情報を消去してセットアップに戻る
    func wipe() {
        KeychainStore.delete()
        credentials = nil
        phase = .setup
    }

    // MARK: バックグラウンド管理（約60秒で再ロック）

    func didEnterBackground() {
        backgroundedAt = Date()
    }

    func willEnterForeground() {
        guard phase == .unlocked, let at = backgroundedAt else { return }
        if Date().timeIntervalSince(at) > 60 {
            lock()
        }
        backgroundedAt = nil
    }
}
