<#
.SYNOPSIS
    Intune Win32 install script: NetSupport School 14.00.0015, Student only, in room Ephraim.

.DESCRIPTION
    Runs as SYSTEM. Installs the Student component of NetSupport School (the client that a Tutor
    connects to) from NetSupport's MSI, licensed with the values on the install command line, in
    room Ephraim. The room is the only difference from NetSupportSchoolStudent/14-Nephi.

    Steps:
      1. Checks the license parameters (that they aren't the README's placeholders) and that the
         device has VBScript, which the MSI's custom actions need.
      2. Looks for NetSupport School already installed, any version (by its upgrade code). Stops
         if it has the Tutor or Tech Console (a teacher's device: removing it would take them
         away) or is newer than 14.00.0015. Otherwise uninstalls it: installing over an existing
         Student keeps its room, whatever ROOMSPEC says, so changing rooms needs a fresh install.
      3. Installs the MSI with STUDENT=1, ROOMSPEC=Ephraim and the license.
      4. Checks that client32u.ini now says RoomSpec=Ephraim.

    Exit codes: 0 on success, 3010 if msiexec asked for a restart, 1618 if another installation
    was in progress (Intune retries), 1 on any other failure.

    Logs, in C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\:
      NetSupportSchoolStudent-Install.log                     this script
      NetSupportSchoolStudent-14.00.0015-Install.log          msiexec
      NetSupportSchoolStudent-Uninstall-<product code>.log    msiexec, for an installed version
                                                              it removed first

.PARAMETER Licensee
    The licensee name from the NetSupport School license, exactly as NetSupport issued it.
.PARAMETER SerialNumber
    The license's serial number.
.PARAMETER MaxClients
    The license's maximum number of clients (Students).
.PARAMETER AuthCode
    The license's authorisation code, such as 0x1234abcd.
#>
param(
    [string] $Licensee,
    [string] $SerialNumber,
    [string] $MaxClients,
    [string] $AuthCode
)
$ErrorActionPreference = 'Stop'

# The Intune Management Extension can start a 32-bit PowerShell. Relaunch as 64-bit so that
# Program Files and HKLM are not redirected to their WOW64 copies. A script with parameters gets
# no @args, so pass the parameters on by name. Windows PowerShell drops an empty argument, which
# would shift the rest, so leave empty ones out: the 64-bit run then reports them as missing.
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $powershell64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    $forward = foreach ($p in $PSBoundParameters.GetEnumerator()) {
        if ("$($p.Value)") { "-$($p.Key)"; "$($p.Value)" }
    }
    & $powershell64 -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @forward
    exit $LASTEXITCODE
}

$Room = 'Ephraim'
$Version = '14.00.0015'
$Msi = Join-Path $PSScriptRoot 'NetSupport School.msi'
$UpgradeCode = '{AEE1C349-6307-48E9-B504-A9FA23EB8BDC}'          # every NetSupport School MSI
$ManagerUpgradeCode = '{BF9D16C2-4C5B-41E9-B1D2-80B660354E23}'   # NetSupport Manager, which the MSI refuses to install next to
$Ini = Join-Path ${env:ProgramFiles(x86)} 'NetSupport\NetSupport School\client32u.ini'

$LogDir = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Start-Transcript -Path (Join-Path $LogDir 'NetSupportSchoolStudent-Install.log') -Append | Out-Null

$installer = New-Object -ComObject WindowsInstaller.Installer
function Get-MsiValue([string]$Name, [object[]]$Arguments) {
    # Plain strings: a value that went through the pipeline is wrapped in a PSObject, which COM
    # rejects (DISP_E_TYPEMISMATCH). Every property used here takes strings.
    $plain = [object[]]@($Arguments | ForEach-Object { [string]$_ })
    $installer.GetType().InvokeMember($Name, 'GetProperty', $null, $installer, $plain)
}
function Get-RelatedProduct([string]$Code) { @(Get-MsiValue 'RelatedProducts' @($Code) | ForEach-Object { $_ }) }

# The Student's room: RoomSpec in the [Client] section of client32u.ini (Detect.ps1 reads it the same way).
function Get-StudentRoom {
    if (-not (Test-Path -LiteralPath $Ini)) { return $null }
    $section = ''
    foreach ($line in Get-Content -LiteralPath $Ini) {
        if ($line -match '^\s*\[(.+)\]\s*$') { $section = $Matches[1]; continue }
        if ($section -eq 'Client' -and $line -match '^\s*RoomSpec\s*=(.*)$') { return $Matches[1].Trim() }
    }
    return $null
}

# The exit code of an installer that failed, for the catch block below.
$script:FailedCode = $null

# $Shown is the command line for the log: the install's own has the license in it.
function Invoke-Msiexec([string]$Arguments, [string]$Shown, [int[]]$SuccessCodes) {
    # Write-Host, not Write-Output: this function's output is its exit code. The transcript still logs it.
    Write-Host "Running: msiexec.exe $Shown"
    $process = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden
    Write-Host "Exit code: $($process.ExitCode)"
    if ($SuccessCodes -notcontains $process.ExitCode) {
        $script:FailedCode = $process.ExitCode
        throw "msiexec failed with exit code $($process.ExitCode)"
    }
    return $process.ExitCode
}

$exitCode = 0
try {
    # --- 1. Parameters and VBScript --------------------------------------------------------------
    $license = [ordered]@{ Licensee = $Licensee; SerialNumber = $SerialNumber; MaxClients = $MaxClients; AuthCode = $AuthCode }
    foreach ($name in $license.Keys) {
        $value = "$($license[$name])".Trim()
        if (-not $value) { throw "-$name is missing. Put the license values in the Intune install command (see the README)." }
        if ($value -match '^<.*>$') { throw "-$name is still the README's placeholder $value. Put the license values in the Intune install command." }
    }
    if ($MaxClients -notmatch '^\s*\d+\s*$') { throw '-MaxClients must be a number.' }
    Write-Output "License parameters given (values not logged). Room: $Room"

    if (-not (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'SysWOW64\vbscript.dll'))) {
        throw ('VBScript is not installed (C:\Windows\SysWOW64\vbscript.dll is missing). NetSupport School''s ' +
            'MSI runs VBScript custom actions and fails without it. Add the VBSCRIPT optional feature, or use a ' +
            'NetSupport School version that doesn''t need it.')
    }

    # --- 2. NetSupport already on the device -------------------------------------------------------
    if (Get-RelatedProduct $ManagerUpgradeCode) {
        throw 'NetSupport Manager is installed. NetSupport School''s MSI refuses to install next to it; remove it first.'
    }
    foreach ($code in Get-RelatedProduct $UpgradeCode) {
        $installed = Get-MsiValue 'ProductInfo' @($code, 'VersionString')
        # 3: installed locally. An older version may not have a feature by that name, so an error counts as no.
        $features = @('Tutor', 'TechConsole') | Where-Object {
            try { (Get-MsiValue 'FeatureState' @($code, $_)) -eq 3 } catch { $false }
        }
        Write-Output "Installed: NetSupport School $installed ($code), room '$(Get-StudentRoom)', other components: $(if ($features) { $features -join ', ' } else { 'none' })"
        if ($features) {
            throw "This device has the NetSupport School $($features -join ' and '). This app is for student devices; it would remove them. Unassign it from this device."
        }
        if ([version]$installed -gt [version]$Version) {
            throw "A newer NetSupport School ($installed) is installed. Update this package instead of going back to $Version."
        }
        # A fresh install is the only way to change the room: installing over a Student keeps its room.
        $log = Join-Path $LogDir "NetSupportSchoolStudent-Uninstall-$($code.Trim('{}')).log"
        $uninstallArgs = "/x $code /qn /norestart /l*v `"$log`""
        # 1605: it went in the meantime
        $result = Invoke-Msiexec $uninstallArgs $uninstallArgs @(0, 1605, 3010)
        if ($result -eq 3010) { $exitCode = 3010 }
        if ((Get-MsiValue 'ProductState' @($code)) -eq 5) { throw "NetSupport School $code is still installed after msiexec /x." }
    }

    # --- 3. Install --------------------------------------------------------------------------------
    $log = Join-Path $LogDir "NetSupportSchoolStudent-$Version-Install.log"
    $common = "/i `"$Msi`" /qn /norestart STUDENT=1 ROOMSPEC=`"$Room`" NSM_EVAL=0"
    # Windows Installer escapes a double quote inside a quoted value by doubling it.
    $licenseArgs = 'NSM_LICENCEE="{0}" NSM_SERIALNO="{1}" NSM_MAXCLIENTS="{2}" NSM_AUTHCODE="{3}"' -f
        $Licensee.Trim().Replace('"', '""'), $SerialNumber.Trim(), $MaxClients.Trim(), $AuthCode.Trim()
    $result = Invoke-Msiexec "$common $licenseArgs /l*v `"$log`"" "$common <license> /l*v `"$log`"" @(0, 1641, 3010)
    if ($result -ne 0) { $exitCode = 3010 }

    # --- 4. Check the room ---------------------------------------------------------------------------
    $now = Get-StudentRoom
    if ($now -ne $Room) {
        throw "msiexec succeeded, but client32u.ini says RoomSpec='$now', not '$Room'. See $log."
    }
    Write-Output "Install complete: NetSupport School Student $Version, room $Room."
} catch {
    Write-Error $_ -ErrorAction Continue
    # Pass "another installation is in progress" through, so Intune retries.
    $exitCode = if ($script:FailedCode -eq 1618) { 1618 } else { 1 }
} finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
