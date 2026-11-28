import SwiftUI

/// 初回セットアップ：APIトークン（推奨）/ Global API Key の2方式。
/// 検証に成功した認証情報だけを Keychain に保存する。
struct SetupView: View {
    @EnvironmentObject var auth: AuthStore
    @State private var method: AuthMethod = .token
    @State private var token = ""
    @State private var email = ""
    @State private var apiKey = ""
    @State private var isVerifying = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                Picker("認証方式", selection: $method) {
                    Text("APIトークン（推奨）").tag(AuthMethod.token)
                    Text("Global API Key").tag(AuthMethod.global)
                }
                .pickerStyle(.segmented)

                if method == .token {
                    tokenForm
                } else {
                    globalForm
                }

                if let errorMessage {
                    ErrorCard(message: errorMessage)
                }

                Button {
                    Task { await verifyAndSave() }
                } label: {
                    HStack {
                        if isVerifying { ProgressView() }
                        Text(isVerifying ? "確認中…" : "検証して保存")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .disabled(isVerifying || !canSubmit)
            }
            .padding()
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "cloud.fill")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text("CF Manager")
                .font(.title.bold())
                .foregroundStyle(.white)
            Text("Cloudflare の認証情報を1回だけ設定します。\n次回からは Face ID で開けます。")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.top, 24)
    }

    private var tokenForm: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("APIトークン", systemImage: "key.fill")
                    .font(.headline)
                Text("権限を絞れるので、こちらがおすすめです。必要な権限は「設定」タブにも書いてあります。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField("トークンを入力", text: $token)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                pasteButton { token = $0 }
            }
        }
    }

    private var globalForm: some View {
        VStack(spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Label("警告：アカウント全権です", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.red)
                    Text("Global API Key は DNS・Workers・ドメインなどアカウントの全操作ができる鍵です。漏れると取り返しがつきません。本当に必要な時だけ使ってください。")
                        .font(.caption)
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Global API Key", systemImage: "key.fill")
                        .font(.headline)
                    TextField("メールアドレス", text: $email)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    SecureField("Global API Key を入力", text: $apiKey)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    pasteButton { apiKey = $0 }
                }
            }
        }
    }

    /// 貼り付けボタン：読み取った直後にクリップボードを消す（鍵を残さない）
    private func pasteButton(_ assign: @escaping (String) -> Void) -> some View {
        Button {
            if let s = UIPasteboard.general.string, !s.isEmpty {
                assign(s.trimmingCharacters(in: .whitespacesAndNewlines))
                UIPasteboard.general.items = []
            }
        } label: {
            Label("クリップボードから貼り付け（貼ったら消去）", systemImage: "doc.on.clipboard")
                .font(.caption)
        }
        .buttonStyle(.glass)
    }

    private var canSubmit: Bool {
        switch method {
        case .token: return !token.trimmingCharacters(in: .whitespaces).isEmpty
        case .global: return !email.trimmingCharacters(in: .whitespaces).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func verifyAndSave() async {
        errorMessage = nil
        isVerifying = true
        defer { isVerifying = false }
        let creds: Credentials
        switch method {
        case .token:
            creds = Credentials(method: .token,
                                token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        case .global:
            creds = Credentials(method: .global,
                                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                                apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        do {
            try await CloudflareAPI.verify(credentials: creds) // 保存前に必ず検証
            try KeychainStore.save(creds)
            token = ""; apiKey = ""
            auth.completeSetup(with: creds)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
