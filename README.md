# ws2016-precheck-kit

Windows Server 2016 → 2025 へ上げる前に、「上げると何が壊れるか」を調べる **読み取り専用** の PowerShell スクリプトです。
2016 の延長サポートは **2027-01-12** に終わります([Microsoft の案内](https://www.microsoft.com/en-us/windows-server/blog/2026/02/25/planning-ahead-for-windows-server-2016-end-of-support/))。

> **状態: v0.1(自己テストのみ。Windows Server 2016 の実機での検証はこれから)**
> 実機で動かした結果は [docs/verification-log.md](docs/verification-log.md) に追記していきます。使うときは、必ず本番の前に検証環境で試してください。

## 何をするか
サーバー上で実行すると、次を調べて CSV と HTML(`report.html`)を出します。**設定変更・ファイル変更・再起動は一切しません。**

| 分類 | 内容 |
|---|---|
| サーバー概要 | OS/エディション/Core か GUI か/DC かどうか/ディスク空き/再起動待ち/最終パッチ/役割と機能 |
| 動いているもの | Microsoft 以外のサービス(実行アカウント)、インストール済みソフト、タスクスケジューラ(実行ユーザー・実行コマンド・最終結果) |
| スクリプトの中身 | タスクから呼ばれる `.bat/.cmd/.ps1/.vbs` を読み、`wmic` / `powershell -version 2` / VBScript / SMTP 送信 を検索 |
| 2025 で壊れる候補 | 署名なしの SMB 接続、SMB1、NTLMv1(LmCompatibilityLevel)、TLS 1.0/1.1、SMTP サーバー機能、IIS 6 管理コンソール、WINS/NLB、IIS サイトとアプリプール、期限切れ間近の証明書 |

検査できなかった項目は黙って飛ばさず、必ず「警告」として出します。

## 使い方
1. このフォルダをサーバーに置く(ネットワーク越しでなくローカルに)
2. `Run-Precheck.bat` をダブルクリック(管理者権限に自動で切り替わります)
3. `out_<サーバー名>\report.html` を開く。一覧は `99_findings.csv`

PowerShell から直接:
```powershell
powershell -ExecutionPolicy Bypass -File .\Run-Precheck.ps1 -OutDir C:\precheck-out
```
要件: Windows PowerShell 5.1(Windows Server 2016 に標準)。管理者権限。

## 自己テスト
`Run-SelfTest.bat`(管理者)。ダミーのタスクとスクリプトを作り、狙った 8 項目が検出されるか(誤検知がないか)を判定して、最後に全て削除します。
タスクにトリガーはなく、実行されません。

## 判定について
- 重要 / 警告 / 注意 / 情報 の 4 段階。「重要」「警告」が残る間は要対応です。
- 判定は目安です。**全項目を網羅するものではありません**(検査対象は [docs/checks.md](docs/checks.md))。
- 実行した時点の状態だけが対象です。SMB 接続は、接続がある時間帯(業務時間中)にも実行してください。

## 注意
- 現状は日本語表示のみです。
- 自分の管理するサーバーでのみ使ってください。
- 無保証です(MIT License)。

## 関連
- 前作: [sql2016-precheck-kit](https://github.com/kitanote26/sql2016-precheck-kit)(SQL Server 2016 の移行前チェック)
