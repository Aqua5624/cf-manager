# CF Manager

Cloudflare を iPhone から管理するための非公式アプリ。ブラウザでダッシュボードを開くのが面倒、を解消するために作った。Liquid Glass デザイン、**iOS 26 以降専用**。

- バンドルID：`com.aqua5624.CFM`
- バージョン：0.1.0
- 通信先は端末から `api.cloudflare.com` へ直接。自前サーバーは経由しない

## できること（v0.1）

- **概要**：統計グリッド（ドメイン数 / アクティブ / 一時停止中 / Workers 数）、アカウント一覧、全ゾーン（ステータス・プラン）、認証状態、あとアカウント監査ログから直近の操作を表示する「最近のアクティビティ」（監査ログの読み取り権限がない場合は小さく注記するだけ）
- **Workers**：全アカウント分の Worker 一覧と詳細（設定・バインディング・Observability の概要）
- **ドメイン**：Workers カスタムドメインをゾーンごとに表示
- **ゾーン詳細**
- **DNS（フル CRUD）**：レコードの追加・編集・削除。対応タイプは A / AAAA / CNAME / MX / TXT / NS / SRV / CAA / PTR。名前・内容・TTL（自動＋主な値）・プロキシ（A/AAAA/CNAME）・優先度（MX/SRV）・コメントに対応。検索とタイプ絞り込み、削除は確認ダイアログ付き
- **WAF**：カスタムルール（http_request_firewall_custom）の一覧表示（読み取り専用）
- **アクセス解析**：直近24時間 / 7日間の合計リクエスト数と User Agent 上位
- **基本操作**：キャッシュの全パージ（確認ダイアログ付き）と URL 指定パージ
- **設定**：認証方式の確認（マスク表示）、認証情報の消去、トークン権限ガイド

## ゾーンは「全件」表示する

作るきっかけになった既存アプリ（Reddit で見つけたもの）は、Global Key でログインすると **ドメインが1つしか表示されなかった**。原因としてありがちなのが「一覧 API の1ページ目しか読んでいない」作り。

CF Manager はこの欠陥を踏まないよう、一覧系はすべて **ページネーションを最後まで取得** する：

- ゾーン：`GET /zones` を `result_info.total_pages` まで全ページ取得。概要とゾーン一覧には API が申告した総件数（`total_count`）を表示するので、取りこぼしに気づける
- アカウントが複数ある場合も、先頭のアカウントだけで打ち切らず **全アカウント分を集約** する（Workers / カスタムドメイン / 件数）
- DNS レコード・Workers・カスタムドメインも同様に全ページ取得
- **全ドメインが最初から対象**。件数制限も「アップグレードで解放」のような課金要素もない（あの既存アプリは7件中1件だけ表示して、残りは有料プランだった）

## 認証（2方式）

初回だけ設定すれば、次回からは Face ID で開ける。

1. **API トークン（推奨）**：トークンを1つ貼るだけ。保存前に `GET /user/tokens/verify` で検証し、無効なものは保存しない
2. **Global API Key**：メールアドレス＋キー。**アカウント全権** なので、入力前に警告を表示する。保存前に `GET /user` で検証する

### セキュリティ設計

- 保存は Keychain の `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly`（この端末のみ、iCloud 同期なし、バックアップに出ない）
- 起動時と、バックグラウンド約60秒経過後の復帰時に Face ID / 端末パスコードで認証
- 保存した認証情報は全文表示しない（マスク表示のみ、コピーボタンなし）
- 貼り付けで取り込んだらクリップボードを消去する
- アプリ切り替え画面では中身を覆って見せない
- 認証情報をログ・解析・外部サーバーへ送ることはない。設定からいつでも消去できる

### トークンに付ける権限の目安

最初に広めのトークンを1回作っておくと、「権限がありません（403）」で止まりにくい。対象リソースは **全アカウント / 全ゾーン** 推奨（絞るとゾーンの取りこぼしの原因になる）。

| スコープ | 権限 | 用途 |
|---|---|---|
| Account / Workers Scripts | Edit | Workers 一覧・詳細 |
| Account / Workers Custom Domains | Read | カスタムドメイン |
| Zone / Zone | Read | ゾーン一覧 |
| Zone / DNS | Edit | DNS レコードの追加・編集・削除 |
| Zone / Zone Settings | Read | ゾーン設定の参照 |
| Zone / Firewall Services | Edit | WAF ルールの表示 |
| Zone / Analytics | Read | アクセス解析・UA 集計 |
| Zone / Cache Purge | Purge | キャッシュパージ |
| Account / Pages | Edit | 将来用 |

権限が足りない操作は、画面に「権限がありません（403）」と Cloudflare のエラーメッセージ付きで表示される。

## ビルドとインストール

Mac 不要。GitHub Actions（macos-26 / Xcode 26）で署名なし IPA をビルドする。

1. このリポジトリに push すると `Build unsigned IPA` ワークフローが走る
2. Release `ipa-latest` に `CFManager-unsigned-v0.1.0.ipa` が置かれる
3. AltStore Classic または LiveContainer で署名してインストール（**iOS 26 以降**が必要）

プロジェクトファイル（`CFManager.xcodeproj/project.pbxproj`）は `tools/gen_pbxproj.py` で生成している。ソースを追加したら生成スクリプトの `sources` にも追加して再実行すること。

## 注意

- Cloudflare 公式アプリではない
- DNS の削除やキャッシュの全パージなど、取り消せない操作は確認ダイアログを挟んでいるが、実行前に内容をよく確認すること
