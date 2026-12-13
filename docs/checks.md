# 検査項目と根拠

「2025 でどうなるか」の根拠は Microsoft の公式ドキュメントです(2026-12 時点で確認)。変わることがあるので、実施前に最新を確認してください。

| 項目 | 2025 での状態 | 根拠 |
|---|---|---|
| 直接アップグレード | 2016 → 2025 は 1 回でインプレース可能(ISOから。評価版は不可) | [Upgrade overview](https://learn.microsoft.com/windows-server/get-started/upgrade-overview) |
| SMB 署名 | 外向き・内向きの SMB 接続は署名が既定で必須(Windows 11 24H2 と Windows Server 2025 から) | [SMB security hardening](https://learn.microsoft.com/en-us/windows-server/storage/file-server/smb-security-hardening) / [SMB signing](https://learn.microsoft.com/en-us/windows-server/storage/file-server/smb-signing) |
| NTLMv1 | 削除 | [Removed/deprecated features in WS2025](https://learn.microsoft.com/windows-server/get-started/removed-deprecated-features-windows-server-2025) |
| TLS 1.0/1.1 | 既定で無効 | [Deprecated features](https://learn.microsoft.com/en-us/windows-server/get-started/deprecated-features) |
| WMIC | Windows 11 では 2026年9月の更新までに削除済み(FoD としても提供終了)。Windows Server 2025 は Microsoft の該当ページの対象から外れた(2026-08-26 改訂)が、将来の扱いは不確かなので、PowerShell(Get-CimInstance)へ置き換えておくのが安全 | [KB5067470](https://support.microsoft.com/help/5067470) |
| PowerShell 2.0 | 2025年9月の更新で Server 2025 から削除 | [KB5065506](https://support.microsoft.com/help/5065506) |
| VBScript | オプション機能として存在。将来 既定で無効 → 削除予定 | [Deprecated features](https://learn.microsoft.com/en-us/windows-server/get-started/deprecated-features) |
| SMTP サーバー機能 | 削除(OS内に代替なし) | [Removed features](https://learn.microsoft.com/windows-server/get-started/removed-deprecated-features-windows-server-2025) |
| IIS 6 管理コンソール | 削除 | 同上 |
| WINS | 2025 では利用可。次のリリースで削除予定(2034年11月までサポート) | [KB5071836](https://support.microsoft.com/help/5071836) |

## 本キットが見ていないもの(v0.1)
- サーバー権限/ローカルユーザー/グループ、証明書ストア全体、ODBC DSN、hosts、プリンターとポート
- 受信側の SMB(NAS・複合機・スキャナーなど、このサーバーに接続してくる機器)
- アプリケーション固有の互換性(ベンダー対応表の確認が必要)
- Active Directory / DNS / DHCP / ファイルサーバー等、役割ごとの移行手順
