<#
 自己テスト: 検出ロジックが正しく動くかを確認します(管理者で実行)。
 ダミーのタスク(実行されない・トリガーなし)とスクリプトを作り、Run-Precheck.ps1 が期待どおり検出するかを判定し、最後に全て削除します。
#>
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$work = Join-Path $root 'selftest_work'
$out  = Join-Path $root 'selftest_out'
$prefix = 'PRECHECK_SELFTEST_'
New-Item -ItemType Directory -Force $work | Out-Null
if (Test-Path $out) { Remove-Item $out -Recurse -Force }

# ダミースクリプト(中身で検出させる)
Set-Content -Path (Join-Path $work 'job_wmic.bat')  -Value "@echo off`r`nwmic os get caption`r`n" -Encoding ASCII
Set-Content -Path (Join-Path $work 'job_ps2.cmd')   -Value "@echo off`r`npowershell.exe -NoProfile -Version 2 -File C:\x.ps1`r`n" -Encoding ASCII
Set-Content -Path (Join-Path $work 'job_vbs.vbs')   -Value "WScript.Echo ""hello""" -Encoding ASCII
Set-Content -Path (Join-Path $work 'job_clean.bat') -Value "@echo off`r`necho clean`r`n" -Encoding ASCII
Set-Content -Path (Join-Path $work 'job_mail.ps1')  -Value "Send-MailMessage -To a@example.com -From b@example.com -SmtpServer localhost -Subject t" -Encoding ASCII

$defs = @(
  @{ Name='WMIC_DIRECT'; Exec='cmd.exe'; Args='/c wmic cpu get name' },
  @{ Name='VBS_DIRECT';  Exec='cscript.exe'; Args=('//nologo "{0}"' -f (Join-Path $work 'job_vbs.vbs')) },
  @{ Name='PS2_DIRECT';  Exec='powershell.exe'; Args='-NoProfile -Version 2 -Command "Get-Date"' },
  @{ Name='BAT_WMIC';    Exec=(Join-Path $work 'job_wmic.bat'); Args='' },
  @{ Name='CMD_PS2';     Exec=(Join-Path $work 'job_ps2.cmd'); Args='' },
  @{ Name='PS1_MAIL';    Exec='powershell.exe'; Args=('-NoProfile -File "{0}"' -f (Join-Path $work 'job_mail.ps1')) },
  @{ Name='CLEAN';       Exec=(Join-Path $work 'job_clean.bat'); Args='' }
)
try {
  foreach ($d in $defs) {
    $act = if ($d.Args) { New-ScheduledTaskAction -Execute $d.Exec -Argument $d.Args } else { New-ScheduledTaskAction -Execute $d.Exec }
    Register-ScheduledTask -TaskName ($prefix + $d.Name) -Action $act -Description 'precheck selftest (safe to delete)' -Force | Out-Null
  }
  & (Join-Path $root 'Run-Precheck.ps1') -OutDir $out | Out-Null
  $f = Import-Csv (Join-Path $out '99_findings.csv') -Encoding UTF8

  $tests = @(
    @{ Label='wmic直書きのタスク';        Test={ $f | Where-Object { $_.Category -eq 'タスク' -and $_.Item -like '*WMIC*' -and $_.Item -like "*${prefix}WMIC_DIRECT*" } } },
    @{ Label='VBScript直書きのタスク';    Test={ $f | Where-Object { $_.Category -eq 'タスク' -and $_.Item -like '*VBScript*' -and $_.Item -like "*${prefix}VBS_DIRECT*" } } },
    @{ Label='PowerShell 2.0 直書き';     Test={ $f | Where-Object { $_.Category -eq 'タスク' -and $_.Item -like '*PowerShell 2.0*' -and $_.Item -like "*${prefix}PS2_DIRECT*" } } },
    @{ Label='bat内のwmic(スクリプト検索)'; Test={ $f | Where-Object { $_.Category -eq 'スクリプト' -and $_.Item -like '*WMIC*' -and $_.Item -like '*job_wmic.bat*' } } },
    @{ Label='cmd内のPowerShell 2.0';     Test={ $f | Where-Object { $_.Category -eq 'スクリプト' -and $_.Item -like '*PowerShell 2.0*' -and $_.Item -like '*job_ps2.cmd*' } } },
    @{ Label='ps1内のSMTP送信';           Test={ $f | Where-Object { $_.Category -eq 'スクリプト' -and $_.Item -like '*SMTP*' -and $_.Item -like '*job_mail.ps1*' } } },
    @{ Label='.vbs の検出';               Test={ $f | Where-Object { $_.Category -eq 'スクリプト' -and $_.Item -like '*VBScript*' -and $_.Item -like '*job_vbs.vbs*' } } },
    @{ Label='誤検知なし(クリーンなbat)';  Test={ $r = $f | Where-Object { $_.Item -like '*job_clean.bat*' -or $_.Item -like "*${prefix}CLEAN*" }; if ($r) { $null } else { 'ok' } } }
  )
  $fail = 0
  foreach ($t in $tests) {
    $r = & $t.Test
    if ($r) { Write-Host ("PASS  " + $t.Label) -ForegroundColor Green } else { Write-Host ("FAIL  " + $t.Label) -ForegroundColor Red; $fail++ }
  }
  Write-Host ""
  if ($fail -eq 0) { Write-Host "自己テスト: すべて合格 ($($tests.Count)/$($tests.Count))" -ForegroundColor Green } else { Write-Host "自己テスト: $fail 件失敗" -ForegroundColor Red }
}
finally {
  foreach ($d in $defs) { Unregister-ScheduledTask -TaskName ($prefix + $d.Name) -Confirm:$false -ErrorAction SilentlyContinue }
  Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
  Write-Host "後片付け完了(テスト用タスクとファイルを削除しました)"
}
