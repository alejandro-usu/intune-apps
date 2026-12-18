<#
.SYNOPSIS
    Intune Win32 install script for LapLogoff 2.0.0.

.DESCRIPTION
    Runs as SYSTEM. Compiles LapLogoff.cs with the .NET Framework's own C# compiler (part of
    Windows), installs LapLogoff.exe to C:\Program Files\LapLogoff, and registers the scheduled
    task \LapLogoff\Lid close sign-out, which runs it as SYSTEM at boot. Then starts it, so no
    restart is needed, and checks that it is running.

    Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\LapLogoff-Install.log
#>
$ErrorActionPreference = 'Stop'

# The Intune Management Extension can start a 32-bit PowerShell. Relaunch as 64-bit so that
# Program Files and HKLM are not redirected to their WOW64 copies.
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $powershell64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    & $powershell64 -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @args
    exit $LASTEXITCODE
}

$AppLogName = 'LapLogoff'
$Version = '2.0.0'
$LogDir = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Start-Transcript -Path (Join-Path $LogDir "$AppLogName-Install.log") -Append | Out-Null

$InstallDir = Join-Path $env:ProgramFiles 'LapLogoff'
$Exe = Join-Path $InstallDir 'LapLogoff.exe'
$TaskPath = '\LapLogoff\'
$TaskName = 'Lid close sign-out'

function Stop-LapLogoff {
    $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($task) { $task | Stop-ScheduledTask }
    Get-Process -Name 'LapLogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe } | Stop-Process -Force
    for ($i = 0; $i -lt 20 -and (Get-Process -Name 'LapLogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe }); $i++) {
        Start-Sleep -Milliseconds 500
    }
}

# The task, as XML so every setting is explicit:
# - at boot, as SYSTEM, and again every 5 minutes: if LapLogoff has stopped, that starts it again;
#   if it is running, IgnoreNew leaves it alone
# - on battery too, with no time limit, at normal priority
$TaskXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>LapLogoff $Version (Intune app): signs out whoever is at the console when the laptop lid closes.</Description>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Repetition>
        <Interval>PT5M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
    </BootTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>5</Priority>
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>999</Count>
    </RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$Exe</Command>
    </Exec>
  </Actions>
</Task>
"@

$exitCode = 0
try {
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path -LiteralPath $csc)) {
        throw "The .NET Framework 4 C# compiler isn't at $csc. Windows 10 and 11 include it; see the README's requirement rule."
    }

    # Compile into a fresh folder first, so a failed build leaves any installed copy alone.
    $build = Join-Path $env:TEMP ("LapLogoff-build-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $build -Force | Out-Null
    $built = Join-Path $build 'LapLogoff.exe'
    Write-Output "Compiling with $csc"
    $cscOutput = & $csc /nologo /target:winexe /optimize+ "/out:$built" /reference:System.Windows.Forms.dll (Join-Path $PSScriptRoot 'LapLogoff.cs')
    $cscOutput | ForEach-Object { Write-Output "  csc: $_" }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $built)) { throw "csc.exe failed with exit code $LASTEXITCODE" }
    $builtVersion = (Get-Item -LiteralPath $built).VersionInfo.ProductVersion
    if ($builtVersion -ne $Version) { throw "Compiled LapLogoff.exe is version '$builtVersion', expected '$Version'" }

    # An earlier LapLogoff 2.x: stop it so its file can be replaced.
    Stop-LapLogoff

    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Copy-Item -LiteralPath $built -Destination $Exe -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'LapLogoff.cs') -Destination $InstallDir -Force
    Remove-Item -LiteralPath $build -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output "Installed $Exe ($builtVersion)"

    Register-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Xml $TaskXml -Force | Out-Null
    Write-Output "Registered scheduled task $TaskPath$TaskName"

    # LapLogoff 1's leftovers. Its uninstall script removes its task but can't delete laplogoff.exe
    # while the copy it started in the WsiAccount session is running, so stop that copy. Remove its
    # folder only if its task is gone (LapLogoff 1 uninstalled), so an installed LapLogoff 1 still
    # passes its own detection.
    $oldDir = Join-Path $env:ProgramFiles 'USU\LapLogoff'
    Get-Process -Name 'laplogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$oldDir\*" } | ForEach-Object {
        Write-Output "Stopping LapLogoff 1 (process $($_.Id), session $($_.SessionId))"
        Stop-Process -Id $_.Id -Force
    }
    if ((Test-Path -LiteralPath $oldDir) -and -not (Get-ScheduledTask -TaskPath '\' -TaskName 'LapLogoff' -ErrorAction SilentlyContinue)) {
        Start-Sleep -Seconds 1
        Remove-Item -LiteralPath $oldDir -Recurse -Force -ErrorAction SilentlyContinue
        $usuDir = Split-Path $oldDir
        if ((Test-Path -LiteralPath $usuDir) -and -not (Get-ChildItem -LiteralPath $usuDir -Force)) {
            Remove-Item -LiteralPath $usuDir -Force -ErrorAction SilentlyContinue
        }
        Write-Output "Removed LapLogoff 1's leftover folder $oldDir"
    }

    Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
    $running = $null
    for ($i = 0; $i -lt 20 -and -not $running; $i++) {
        Start-Sleep -Milliseconds 500
        $running = Get-Process -Name 'LapLogoff' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe }
    }
    if (-not $running) {
        $info = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName | Get-ScheduledTaskInfo
        throw ("LapLogoff isn't running after starting the task (last result 0x{0:X8}). See LapLogoff-Activity.log." -f $info.LastTaskResult)
    }
    Write-Output "LapLogoff is running (process $($running.Id))."

    Write-Output 'Install complete.'
} catch {
    Write-Error $_ -ErrorAction Continue
    $exitCode = 1
} finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
