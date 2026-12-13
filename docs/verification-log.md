# 検証ログ

## 2026-12-13 v0.1 自己テスト(Windows Server 2016 実機ではない)
- 環境: Windows 11 Home(ビルド 10.0.26300)/ PowerShell 5.1 / 管理者
- `Run-SelfTest.bat`: 8/8 合格(wmic 直書き、VBScript 直書き、PowerShell 2.0 直書き、bat 内の wmic、cmd 内の PowerShell 2.0、ps1 内の SMTP 送信、.vbs の検出、クリーンなバッチの誤検知なし)
- このPCには定義が壊れたタスクがあり `Get-ScheduledTask` が失敗した。XML 直接読みへの切替で検査が完了することを確認

### 実機で見つけて直したバグ
1. HTML 作成用に定義した関数名 `H` が、標準エイリアス `H`(Get-History)と衝突して落ちた → 名前を変更
2. SMB 接続が 0 件のとき `Export-Csv` が null で落ちた → 空でも書き出せるように
3. 壊れたタスク定義が 1 つあると、タスクの検査が全体で失敗した → XML 直読みにフォールバックし、警告に出す
4. PendingFileRenameOperations を「再起動待ち(重要)」にすると通常のPCでも誤検知 → 「情報」に下げた

## 未了
- Windows Server 2016 実機での実行
- 2016 → 2025 のインプレースアップグレード後に、本当に壊れたものとの突き合わせ
