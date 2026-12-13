<#
.SYNOPSIS
  Windows Server 2016 -> 2025 移行前チェック (読み取り専用) v0.1
.DESCRIPTION
  サーバー上で実行すると、2025へ上げる前に確認すべき項目を調べ、CSV と HTML に出力します。
  設定変更・ファイル変更・再起動は一切しません。管理者権限の PowerShell 5.1 で実行してください。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Run-Precheck.ps1 -OutDir C:\precheck-out
#>
param(
  [string]$OutDir = (Join-Path $PSScriptRoot ('out_' + $env:COMPUTERNAME + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))),
  [int]$MaxScriptKB = 512
)
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$script:Findings = New-Object System.Collections.ArrayList
$script:NotChecked = New-Object System.Collections.ArrayList

function Add-Finding([string]$Sev,[string]$Cat,[string]$Item,[string]$Detail,[string]$Action) {
  [void]$script:Findings.Add([pscustomobject]@{ Severity=$Sev; Category=$Cat; Item=$Item; Detail=$Detail; Action=$Action })
}
function Try-Check([string]$Name,[scriptblock]$Block) {
  try { & $Block } catch {
    [void]$script:NotChecked.Add($Name)
    Add-Finding '警告' '検査不可' $Name ("検査できませんでした: " + $_.Exception.Message) '権限・機能の有無を確認し、手動で確認してください'
  }
}
function Get-Reg($path,$name) { try { (Get-ItemProperty -Path $path -Name $name -ErrorAction Stop).$name } catch { $null } }
function Export-Csv8($obj,$file) {
  $a = @($obj | Where-Object { $null -ne $_ })
  $path = Join-Path $OutDir $file
  if ($a.Count -gt 0) { $a | Export-Csv -Path $path -NoTypeInformation -Encoding UTF8 } else { '(該当なし)' | Out-File -FilePath $path -Encoding UTF8 }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Add-Finding '警告' '実行環境' '管理者権限なし' '管理者として実行していないため、一部の項目が検査できない可能性があります' '管理者の PowerShell で再実行してください' }

# ---------- 01 サーバー概要 ----------
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$instType = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'InstallationType'
$edition  = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID'
$domRoleText = @('Standalone Workstation','Member Workstation','Standalone Server','Member Server','Backup DC','Primary DC')[$cs.DomainRole]
$overview = [pscustomobject]@{
  Computer=$env:COMPUTERNAME; OS=$os.Caption; Version=$os.Version; Build=$os.BuildNumber; Edition=$edition; InstallType=$instType
  DomainRole=$domRoleText; Domain=$cs.Domain; Manufacturer=$cs.Manufacturer; Model=$cs.Model
  RAM_GB=[math]::Round($cs.TotalPhysicalMemory/1GB,1); Cores=($cs.NumberOfLogicalProcessors); LastBoot=$os.LastBootUpTime
}
Export-Csv8 @($overview) '01_overview.csv'

Try-Check 'OSバージョン判定' {
  if ($os.Caption -notmatch '2016') { Add-Finding '情報' 'サーバー概要' '対象OS' ("このサーバーは " + $os.Caption + " です(Windows Server 2016 を想定したキットです)") '結果は参考として扱ってください' }
  if ($cs.DomainRole -ge 4) { Add-Finding '重要' 'サーバー概要' 'ドメインコントローラー' 'このサーバーはDCです。DCのインプレースアップグレードは避けるのが一般的です' '新しいDCを追加して役割(FSMO)を移し、旧DCを降格する方式を検討' }
  if ($instType -eq 'Server Core') { Add-Finding '情報' 'サーバー概要' 'Server Core' 'Server Core です。アップグレード時にデスクトップ形態は切り替えられません' '同じ形態(Core)の2025メディアでアップグレード' }
  if ($edition -match 'Essentials') { Add-Finding '重要' 'サーバー概要' 'Essentials エディション' '2016 Essentials は 2027-01 に Essentials 固有機能も終了します。エディション別の移行可否を確認してください' 'Standard へのエディション変更や別方式を検討' }
  if ($edition -match 'Eval') { Add-Finding '情報' 'サーバー概要' '評価版' '評価版エディションです。評価版から製品版媒体でのアップグレードはできません' '製品版に変換してから実施' }
}
Try-Check 'ディスク空き容量' {
  $disks = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
    [pscustomobject]@{ Drive=$_.DeviceID; SizeGB=[math]::Round($_.Size/1GB,1); FreeGB=[math]::Round($_.FreeSpace/1GB,1) } }
  Export-Csv8 $disks '01_disks.csv'
  $sysd = $disks | Where-Object { $_.Drive -eq $env:SystemDrive }
  if ($sysd -and $sysd.FreeGB -lt 32) { Add-Finding '重要' 'サーバー概要' 'システムドライブの空き容量' ("{0} の空きが {1} GB です。2025のインストール要件(最小32GB)と作業領域に不足の恐れ" -f $sysd.Drive,$sysd.FreeGB) '空きを確保してから実施' }
}
Try-Check '再起動待ち' {
  $pend = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
          (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
  if ($pend) { Add-Finding '重要' 'サーバー概要' '再起動待ち' '更新などによる保留中の再起動があります。この状態でのアップグレードは失敗しやすいです' '再起動して保留を解消してから実施' }
  elseif ($null -ne (Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations')) { Add-Finding '情報' 'サーバー概要' 'ファイル名変更の保留あり' 'PendingFileRenameOperations が残っています(通常運用でもよくあります)。再起動で解消されます' 'アップグレード前に1回再起動しておくと安全' }
}
Try-Check '最終パッチ' {
  $hf = Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 1
  if ($hf -and $hf.InstalledOn) {
    $days = ((Get-Date) - $hf.InstalledOn).Days
    if ($days -gt 90) { Add-Finding '注意' 'サーバー概要' '更新プログラムが古い' ("最後の更新適用は {0} ({1}日前)" -f $hf.InstalledOn.ToString('yyyy-MM-dd'),$days) '最新の累積更新を適用してから実施' }
  }
}

# 役割と機能 (サーバーOSのみ)
$feat = $null
Try-Check '役割と機能の取得' {
  if (Get-Command Get-WindowsFeature -ErrorAction SilentlyContinue) {
    $script:feat = Get-WindowsFeature | Where-Object { $_.Installed }
    Export-Csv8 ($script:feat | Select-Object Name,DisplayName,FeatureType) '01_roles_features.csv'
  } else { throw 'Get-WindowsFeature が使えません(サーバーOSではない可能性)' }
}
function Has-Feature($n) { $script:feat -and ($script:feat | Where-Object { $_.Name -eq $n }) }
Try-Check '役割別の指摘' {
  if ((Has-Feature 'RDS-RD-Server') -or (Has-Feature 'RDS-Connection-Broker')) { Add-Finding '重要' '役割' 'リモートデスクトップサービス(RDS)' 'RDS役割入りのサーバーは、インプレースで一度に上げられる世代が制限されるとの報告があります(要公式確認)' '2019/2022 経由、または新規構築+移行を検討' }
  if (Has-Feature 'SMTP-Server') { Add-Finding '重要' '役割' 'SMTP サーバー機能' 'Windows Server 2025 では SMTP Server 機能が削除されています。OS内に代替はありません' 'Exchange や外部SMTP/メールリレー製品へ置き換え' }
  if (Has-Feature 'Web-Lgcy-Mgmt-Console') { Add-Finding '注意' '役割' 'IIS 6 管理コンソール' '2025 では削除されています。IIS 6 互換の管理手順に依存していないか確認' 'IIS マネージャー / PowerShell による管理へ' }
  if (Has-Feature 'WINS') { Add-Finding '注意' '役割' 'WINS サーバー' '2025 では利用可能ですが、次のWindows Serverで削除予定(2034年11月までサポート)' 'DNSベースの名前解決へ計画的に移行' }
  if (Has-Feature 'NLB') { Add-Finding '注意' '役割' 'ネットワーク負荷分散(NLB)' '2025 で非推奨(積極開発の対象外)になりました' '代替構成を検討' }
  if (Has-Feature 'Windows-Internal-Database') { Add-Finding '情報' '役割' 'Windows Internal Database' 'WIDは将来のリリースで削除予定です。WSUS等が使用' '利用しているアプリ(WSUS等)の移行方針を確認' }
  if (Has-Feature 'NET-Framework-Core') { Add-Finding '情報' '役割' '.NET Framework 3.5' '2025 でも導入できますが、インストールソース(sources\sxs)が必要になることがあります' '2025メディアの sxs を用意' }
  if (Has-Feature 'ADCS-Cert-Authority') { Add-Finding '重要' '役割' 'AD 証明書サービス(CA)' 'CAは設定・DB・秘密鍵のバックアップと移行手順の確認が必須です' 'CAのバックアップ取得、移行手順の事前検証' }
  if (Has-Feature 'WDS') { Add-Finding '情報' '役割' '展開サービス(WDS)' '役割の互換性は 2025 のドキュメントで確認してください' '事前に検証環境で確認' }
}

# ---------- 02 動いているもの ----------
Try-Check 'サービス(Microsoft以外)' {
  $svc = Get-CimInstance Win32_Service | Where-Object { $_.PathName -and $_.PathName -notmatch 'system32\\|\\Windows\\|Microsoft' } |
         Select-Object Name,DisplayName,State,StartMode,StartName,PathName
  Export-Csv8 $svc '02_services_nonms.csv'
  $svc | Where-Object { $_.StartName -and $_.StartName -notmatch 'LocalSystem|LocalService|NetworkService|NT AUTHORITY' } | ForEach-Object {
    Add-Finding '情報' '動いているもの' ("サービスの実行アカウント: " + $_.Name) ("{0} が {1} で動作" -f $_.DisplayName,$_.StartName) '移行先で同じアカウント・権限・SPNが必要'
  }
}
Try-Check 'インストール済みソフト' {
  $paths = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
  $sw = Get-ItemProperty $paths -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } |
        Select-Object DisplayName,DisplayVersion,Publisher,InstallDate | Sort-Object DisplayName
  Export-Csv8 $sw '02_software.csv'
}

# タスクスケジューラ + スクリプト内容の検索
$patterns = @(
  @{ Name='WMIC';        Re='(?i)\bwmic(\.exe)?\b';                         Sev='重要'; Msg='wmic を呼び出しています。2025では既定で無効(オプション機能)、将来は削除されます'; Act='Get-CimInstance / Get-WmiObject に書き換え' },
  @{ Name='PowerShell 2.0'; Re='(?i)powershell(\.exe)?\s+.*-v(ersion)?\s+2(\.0)?\b'; Sev='重要'; Msg='PowerShell 2.0 を明示的に使っています。2025では2.0エンジンが削除されています'; Act='5.1 / 7 で動くよう修正' },
  @{ Name='VBScript';    Re='(?i)\bcscript(\.exe)?\b|\bwscript(\.exe)?\b|\.vbs\b'; Sev='注意'; Msg='VBScript を使っています。2025ではオプション機能として存在しますが、将来は既定で無効→削除予定です'; Act='PowerShell への書き換えを計画' },
  @{ Name='SMTP送信';    Re='(?i)Send-MailMessage|System\.Net\.Mail|CDO\.Message|\bblat(\.exe)?\b|\bsmtp\b'; Sev='注意'; Msg='メール送信の処理があります。ローカルのSMTPサービス(2025で削除)に依存していないか確認'; Act='送信先SMTPがローカルでないことを確認' }
)
$taskRows = New-Object System.Collections.ArrayList
$scanFiles = @{}
function Add-TaskRow($path,$name,$state,$runas,$logon,$cmd,$workdir,$lastrun,$lastres) {
  [void]$taskRows.Add([pscustomobject]@{ TaskPath=$path; TaskName=$name; State=$state; RunAs=$runas; LogonType=$logon; Command=$cmd; WorkDir=$workdir; LastRun=$lastrun; LastResult=$lastres })
  foreach ($p in $patterns) { if ($cmd -match $p.Re) { Add-Finding $p.Sev 'タスク' ("[{0}] {1}" -f $p.Name,$name) ("コマンド: " + $cmd) $p.Act } }
  foreach ($m in [regex]::Matches($cmd,'(?i)[a-z]:\\[^"''<>|*?\r\n]+?\.(ps1|bat|cmd|vbs|js)')) { $scanFiles[$m.Value] = $name }
  if ($logon -eq 'Password') { Add-Finding '情報' 'タスク' ("パスワード保存のタスク: " + $name) ("実行ユーザー " + $runas) '移行先でパスワードの再設定が必要' }
}
Try-Check 'タスクスケジューラ' {
  $viaCmdlet = $true
  $tErr = @()
  $tasks = @()
  try { $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue -ErrorVariable tErr | Where-Object { $_.TaskPath -notmatch '^\\Microsoft\\' }) } catch { $viaCmdlet = $false }
  if ($tErr.Count -gt 0) { $viaCmdlet = $false }
  if ($viaCmdlet) {
    foreach ($t in $tasks) {
      $info = $null; try { $info = Get-ScheduledTaskInfo -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction Stop } catch {}
      foreach ($a in $t.Actions) {
        $cmd = ("{0} {1}" -f $a.Execute,$a.Arguments).Trim()
        Add-TaskRow $t.TaskPath $t.TaskName $t.State $t.Principal.UserId ([string]$t.Principal.LogonType) $cmd $a.WorkingDirectory $(if($info){$info.LastRunTime}) $(if($info){'0x{0:X}' -f $info.LastTaskResult})
      }
    }
  } else {
    # 壊れたタスク定義があると Get-ScheduledTask が失敗するため、タスクのXMLを直接読む
    Add-Finding '警告' 'タスク' 'タスク定義に読み取れないものがあります' ('Get-ScheduledTask が失敗しました: ' + (($tErr | ForEach-Object { $_.Exception.Message }) -join ' / ') + ' 。XMLを直接読む方式に切り替えました(最終実行結果は取得できません)') '壊れたタスクの特定・削除を検討(移行時に引き継げない可能性)'
    $root = Join-Path $env:windir 'System32\Tasks'
    Get-ChildItem $root -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\Tasks\\Microsoft\\' } | ForEach-Object {
      $rel = $_.FullName.Substring($root.Length)
      try {
        $x = New-Object System.Xml.XmlDocument; $x.Load($_.FullName)
        $uid = ($x.SelectNodes("//*[local-name()='UserId']") | Select-Object -First 1).InnerText
        $lt  = ($x.SelectNodes("//*[local-name()='LogonType']") | Select-Object -First 1).InnerText
        $execs = $x.SelectNodes("//*[local-name()='Exec']")
        if ($execs.Count -eq 0) { Add-TaskRow (Split-Path $rel) $_.Name '' $uid $lt '(Exec以外のアクション)' '' $null $null }
        foreach ($e in $execs) {
          $c = ($e.SelectNodes("*[local-name()='Command']") | Select-Object -First 1).InnerText
          $ar = ($e.SelectNodes("*[local-name()='Arguments']") | Select-Object -First 1).InnerText
          Add-TaskRow (Split-Path $rel) $_.Name '' $uid $lt (("{0} {1}" -f $c,$ar).Trim()) '' $null $null
        }
      } catch { Add-Finding '警告' 'タスク' ('読み取れないタスク定義: ' + $rel) $_.Exception.Message '該当タスクを確認(壊れている可能性)' }
    }
  }
  Export-Csv8 $taskRows '02_scheduled_tasks.csv'
}
Try-Check 'スクリプト内容の検索' {
  $hits = New-Object System.Collections.ArrayList
  foreach ($f in $scanFiles.Keys) {
    if (-not (Test-Path -LiteralPath $f)) { Add-Finding '警告' 'タスク' ("スクリプトが見つかりません: " + $f) ("タスク " + $scanFiles[$f]) 'パスの存在を確認'; continue }
    if ((Get-Item -LiteralPath $f).Length -gt ($MaxScriptKB*1KB)) { continue }
    $txt = Get-Content -LiteralPath $f -Raw -ErrorAction Stop
    foreach ($p in $patterns) { if ($txt -match $p.Re) {
      [void]$hits.Add([pscustomobject]@{ Task=$scanFiles[$f]; File=$f; Pattern=$p.Name })
      Add-Finding $p.Sev 'スクリプト' ("[{0}] {1}" -f $p.Name,$f) ("タスク「{0}」から呼ばれるスクリプト内で検出。{1}" -f $scanFiles[$f],$p.Msg) $p.Act } }
    if ($f -match '\.vbs$') { Add-Finding '注意' 'スクリプト' ("[VBScript] " + $f) ("タスク「" + $scanFiles[$f] + "」が .vbs を直接実行") 'PowerShell への書き換えを計画' }
  }
  Export-Csv8 $hits '02_script_hits.csv'
}

# ---------- 04 2025で壊れる候補 ----------
Try-Check 'SMB署名(接続先)' {
  $mapped = @(); try { $mapped = Get-SmbMapping } catch {}
  $conn = @(); try { $conn = Get-SmbConnection } catch {}
  Export-Csv8 @($conn | Select-Object ServerName,ShareName,Dialect,Signed,Encrypted,UserName) '04_smb_connections.csv'
  Export-Csv8 @($mapped | Select-Object LocalPath,RemotePath,Status) '04_smb_mappings.csv'
  foreach ($c in $conn) { if ($c.Signed -eq $false) { Add-Finding '重要' 'SMB署名' ("署名なしの接続: \\{0}\{1}" -f $c.ServerName,$c.ShareName) 'このサーバーから署名なしでSMB接続しています。2025では外向きSMBの署名が既定で必須になり、接続できなくなる恐れ' '接続先(NAS/複合機等)で署名を有効化。不可なら 2025 側で RequireSecuritySignature を無効化(非推奨)' } }
  if (@($conn).Count -eq 0) { Add-Finding '情報' 'SMB署名' '現在のSMB接続なし' '検査時点でSMB接続がありません。業務時間中(接続がある時)にも再実行してください' '業務時間帯に再実行' }
  Add-Finding '情報' 'SMB署名' '接続先の確認' '実行時点の接続だけが対象です。NAS・複合機・スキャナーなどからこのサーバーへ接続する場合(受信側)は別途確認が必要です' '2025側で署名必須の既定を確認'
}
Try-Check 'SMB設定' {
  $c = Get-SmbServerConfiguration
  Export-Csv8 @($c | Select-Object EnableSMB1Protocol,EnableSMB2Protocol,RequireSecuritySignature,EnableSecuritySignature,EncryptData,RejectUnencryptedAccess) '04_smb_server_config.csv'
  if ($c.EnableSMB1Protocol) { Add-Finding '重要' 'SMB' 'SMB1 が有効' 'SMB1 が有効です。SMB1 に依存する古い機器がある可能性があります' 'SMB1 依存機器の洗い出しと更新・置換' }
  if (-not $c.RequireSecuritySignature) { Add-Finding '注意' 'SMB' 'サーバー側のSMB署名が必須ではない' '2025 では受信側の署名も段階的に必須化の方向です。署名非対応クライアントの有無を確認' 'クライアント機器の署名対応を確認' }
  $guest = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LanmanWorkstation' 'AllowInsecureGuestLogon'
  if ($guest -eq 1) { Add-Finding '注意' 'SMB' 'ゲストアクセスを許可' 'ゲスト認証での接続を許可しています。署名必須とゲスト認証は併用できません' 'ゲスト不要な構成へ' }
}
Try-Check 'NTLM / 認証' {
  $lm = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' 'LmCompatibilityLevel'
  if ($null -ne $lm -and $lm -lt 3) { Add-Finding '重要' '認証' ("LmCompatibilityLevel = $lm") 'NTLMv1/LM を許可する設定です。2025 では NTLMv1 が削除されています' 'NTLMv1依存の機器・アプリを特定し、v2 に統一(値 5 を推奨)' }
  elseif ($null -eq $lm) { Add-Finding '情報' '認証' 'LmCompatibilityLevel 未設定' '既定値(2016では 3 相当)です。NTLMv2 のみ送信します' '特になし' }
}
Try-Check 'TLS設定' {
  foreach ($v in 'TLS 1.0','TLS 1.1') { foreach ($side in 'Client','Server') {
    $en = Get-Reg ("HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\$v\$side") 'Enabled'
    if ($en -eq 1) { Add-Finding '注意' 'TLS' ("{0} {1} を明示的に有効化" -f $v,$side) '2025 では TLS 1.0/1.1 が既定で無効です。古い連携先に依存している可能性' '連携先を TLS 1.2 以上に更新' } } }
  foreach ($p in 'HKLM:\SOFTWARE\Microsoft\.NETFramework\v4.0.30319','HKLM:\SOFTWARE\WOW6432Node\Microsoft\.NETFramework\v4.0.30319') {
    if ((Get-Reg $p 'SchUseStrongCrypto') -ne 1) { Add-Finding '情報' 'TLS' (".NET 強力な暗号の設定なし: " + $p) '古い .NET アプリが TLS 1.2 で通信できない場合があります' '.NET アプリの通信先とバージョンを確認' }
  }
}
Try-Check 'PowerShell 2.0 / WMIC / VBScript の有無' {
  $ps2 = $null; try { $ps2 = Get-WindowsOptionalFeature -Online -FeatureName MicrosoftWindowsPowerShellV2Root } catch {}
  if ($ps2 -and $ps2.State -eq 'Enabled') { Add-Finding '情報' '機能' 'PowerShell 2.0 が有効' '2025では削除されます。2.0に依存するアプリ・インストーラーがないか確認' '依存アプリの更新' }
  if (Test-Path "$env:windir\System32\wbem\WMIC.exe") { Add-Finding '情報' '機能' 'wmic.exe が存在' '2025では既定で無効(オプション機能)。サードパーティ製監視/資産管理ツールが wmic を使っていないか確認' '監視・資産管理ツールのバージョン確認' }
}
Try-Check 'IIS' {
  if (Get-Module -ListAvailable WebAdministration) {
    Import-Module WebAdministration
    $sites = Get-Website | Select-Object Name,State,PhysicalPath,@{n='Bindings';e={($_.Bindings.Collection | ForEach-Object { $_.protocol + ':' + $_.bindingInformation }) -join ' | '}},ApplicationPool
    Export-Csv8 $sites '04_iis_sites.csv'
    $pools = Get-ChildItem IIS:\AppPools | Select-Object Name,State,managedRuntimeVersion,@{n='Identity';e={$_.processModel.identityType + ':' + $_.processModel.userName}},enable32BitAppOnWin64
    Export-Csv8 $pools '04_iis_apppools.csv'
    foreach ($p in $pools) { if ($p.managedRuntimeVersion -eq 'v2.0') { Add-Finding '注意' 'IIS' ("アプリプール " + $p.Name + " は .NET 2.0/3.5") '.NET 3.5 の導入(sxs)が必要になることがあります' '2025メディアの sxs を用意、または .NET 4.x へ' } }
    Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue | Where-Object { $_.NotAfter -lt (Get-Date).AddDays(90) } | ForEach-Object { Add-Finding '注意' '証明書' ("期限が近い/切れた証明書: " + $_.Subject) ("期限 " + $_.NotAfter.ToString('yyyy-MM-dd')) '移行前に更新' }
  }
}

# ---------- まとめ ----------
$order = @{ '重要'=0; '警告'=1; '注意'=2; '情報'=3 }
$sorted = $script:Findings | Sort-Object { $order[$_.Severity] },Category,Item
Export-Csv8 $sorted '99_findings.csv'
$cnt = @{ '重要'=0; '警告'=0; '注意'=0; '情報'=0 }
foreach ($f in $sorted) { $cnt[$f.Severity]++ }
if ($cnt['重要'] -gt 0 -or $cnt['警告'] -gt 0) { $judge = '要対応あり(Go の前に重要・警告を解消)' } elseif ($cnt['注意'] -gt 0) { $judge = '注意事項あり(内容を確認のうえ Go 判断)' } else { $judge = '検出なし(ただし本ツールは全項目を網羅しません)' }

Add-Type -AssemblyName System.Web
function Enc($s) { [System.Web.HttpUtility]::HtmlEncode([string]$s) }
$rows = ($sorted | ForEach-Object { "<tr class='s{0}'><td>{0}</td><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td></tr>" -f (Enc $_.Severity),(Enc $_.Category),(Enc $_.Item),(Enc $_.Detail),(Enc $_.Action) }) -join "`n"
$html = @"
<!DOCTYPE html><html lang="ja"><head><meta charset="utf-8"><title>移行前チェック $($env:COMPUTERNAME)</title>
<style>body{font-family:'Yu Gothic UI',Meiryo,sans-serif;margin:24px}table{border-collapse:collapse;width:100%}td,th{border:1px solid #bbb;padding:6px 8px;font-size:13px;vertical-align:top}th{background:#eee}
.s重要{background:#fdd}.s警告{background:#ffe9c4}.s注意{background:#fff8cc}.s情報{background:#f4f8ff}</style></head><body>
<h1>Windows Server 移行前チェック(v0.1)</h1>
<p>サーバー: <b>$(Enc $env:COMPUTERNAME)</b> / $(Enc $os.Caption) ($(Enc $os.Version)) / 実行日時: $(Get-Date -Format 'yyyy-MM-dd HH:mm')</p>
<h2>判定: $(Enc $judge)</h2>
<p>重要 $($cnt['重要']) 件 / 警告 $($cnt['警告']) 件 / 注意 $($cnt['注意']) 件 / 情報 $($cnt['情報']) 件</p>
<table><tr><th>重要度</th><th>分類</th><th>項目</th><th>内容</th><th>対応</th></tr>
$rows
</table>
<p>注: 本ツールは読み取り専用です。検査できなかった項目は「警告」に出ます。判定は目安であり、移行の最終判断は実環境での検証が必要です。</p>
</body></html>
"@
[System.IO.File]::WriteAllText((Join-Path $OutDir 'report.html'),$html,(New-Object System.Text.UTF8Encoding($true)))
Write-Host ("完了: {0}" -f $OutDir)
Write-Host ("判定: {0}  (重要 {1} / 警告 {2} / 注意 {3} / 情報 {4})" -f $judge,$cnt['重要'],$cnt['警告'],$cnt['注意'],$cnt['情報'])
