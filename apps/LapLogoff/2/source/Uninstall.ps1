<#
.SYNOPSIS
    Intune Win32 uninstall script for LapLogoff 2.0.0.

.DESCRIPTION
    Runs as SYSTEM. Stops LapLogoff, removes its scheduled task and C:\Program Files\LapLogoff.
    Leaves its logs in the Intune logs folder.

    Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\LapLogoff-Uninstall.log
#>
$ErrorActionPreference = 'Stop'

if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $powershell64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    & $powershell64 -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @args
    exit $LASTEXITCODE
}

$AppLogName = 'LapLogoff'
$LogDir = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Start-Transcript -Path (Join-Path $LogDir "$AppLogName-Uninstall.log") -Append | Out-Null

$InstallDir = Join-Path $env:ProgramFiles 'LapLogoff'
$Exe = Join-Path $InstallDir 'LapLogoff.exe'
$TaskPath = '\LapLogoff\'
$TaskName = 'Lid close sign-out'

$exitCode = 0
try {
    # Stop it first, and make sure it has stopped, before removing what Detect.ps1 checks.
    $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($task) {
        $task | Disable-ScheduledTask | Out-Null
        $task | Stop-ScheduledTask
    }
    Get-Process -Name 'LapLogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe } | Stop-Process -Force
    for ($i = 0; $i -lt 20 -and (Get-Process -Name 'LapLogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe }); $i++) {
        Start-Sleep -Milliseconds 500
    }
    if (Get-Process -Name 'LapLogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe }) {
        throw 'LapLogoff is still running; nothing removed.'
    }
    Write-Output 'LapLogoff stopped.'

    if ($task) {
        Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Confirm:$false
        Write-Output "Removed scheduled task $TaskPath$TaskName"
    }
    # The task folder, if nothing else is in it.
    try {
        $scheduler = New-Object -ComObject 'Schedule.Service'
        $scheduler.Connect()
        $scheduler.GetFolder('\').DeleteFolder($TaskPath.Trim('\'), 0)
    } catch {
        # Not there, or not empty.
    }

    if (Test-Path -LiteralPath $InstallDir) {
        Remove-Item -LiteralPath $InstallDir -Recurse -Force
        Write-Output "Removed $InstallDir"
    }

    Write-Output 'Uninstall complete.'
} catch {
    Write-Error $_ -ErrorAction Continue
    $exitCode = 1
} finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
