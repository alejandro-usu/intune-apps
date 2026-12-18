<#
.SYNOPSIS
    Intune custom detection script for LapLogoff 2.0.0.

.DESCRIPTION
    Intune treats the app as installed when this script writes to stdout and exits 0.
    Installed means: C:\Program Files\LapLogoff\LapLogoff.exe is version 2.0.0, and the scheduled
    task \LapLogoff\Lid close sign-out exists and is enabled. (Whether it is running right now
    isn't checked: the task starts it again within 5 minutes.)
    Set "Run script as 32-bit process on 64-bit clients" to No.
#>
$programFiles = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }

try {
    $exe = Join-Path $programFiles 'LapLogoff\LapLogoff.exe'
    if (-not (Test-Path -LiteralPath $exe)) { exit 1 }
    if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -ne '2.0.0') { exit 1 }

    $task = Get-ScheduledTask -TaskPath '\LapLogoff\' -TaskName 'Lid close sign-out' -ErrorAction Stop
    if (-not $task.Settings.Enabled) { exit 1 }

    Write-Output 'LapLogoff 2.0.0 detected'
    exit 0
} catch {
    exit 1
}
