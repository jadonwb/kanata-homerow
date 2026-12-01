#Requires -Version 5.1
<#
.SYNOPSIS
    Install Kanata Bilateral Homerow Mods on Windows.
.DESCRIPTION
    Renders homerow.kbd.template to %USERPROFILE%\.config\kanata\homerow.kbd,
    validates it with kanata-cli.exe if present, installs a single-instance
    launcher script, registers a logon Scheduled Task, and starts Kanata.
#>
[CmdletBinding()]
param(
    [string]$KanataPath = '',
    [switch]$NoStart
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$TemplateFile = Join-Path $ScriptDir 'homerow.kbd.template'
$ConfigDir = Join-Path $env:USERPROFILE '.config\kanata'
$ConfigFile = Join-Path $ConfigDir 'homerow.kbd'
$LauncherFile = Join-Path $ConfigDir 'start-kanata.ps1'
$TaskName = 'KanataHomerow'
$LegacyTaskName = 'Kanata Home Row Mods'

if (-not (Test-Path -LiteralPath $TemplateFile)) {
    throw "Missing template: $TemplateFile"
}

# Locate kanata.exe
if (-not $KanataPath) {
    $cmd = Get-Command kanata.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $KanataPath = $cmd.Source
    } else {
        $defaultPath = Join-Path $env:LOCALAPPDATA 'Programs\Kanata\kanata.exe'
        if (Test-Path -LiteralPath $defaultPath) {
            $KanataPath = $defaultPath
        }
    }
}

if (-not $KanataPath -or -not (Test-Path -LiteralPath $KanataPath)) {
    throw 'kanata.exe not found. Install Kanata v1.12.0+ (e.g. into %LOCALAPPDATA%\Programs\Kanata\) or pass -KanataPath.'
}

$KanataDir = Split-Path -Parent $KanataPath
$KanataCli = Join-Path $KanataDir 'kanata-cli.exe'

Write-Host "-> Kanata: $KanataPath"

# Render homerow.kbd for Windows (strip Linux-only defcfg options)
New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null

$lines = Get-Content -LiteralPath $TemplateFile
$rendered = New-Object System.Collections.Generic.List[string]
foreach ($line in $lines) {
    if ($line -match '^\s*\{\{DEVICE_CONFIG\}\}\s*$') {
        $rendered.Add('  ;; Native Windows keyboard hook; no device path required.')
    } elseif ($line -match '^\s*linux-(continue-if-no-devs-found|device-detect-mode)\b') {
        continue
    } else {
        $rendered.Add($line)
    }
}

# Write UTF-8 without BOM
[System.IO.File]::WriteAllLines($ConfigFile, $rendered, [System.Text.UTF8Encoding]::new($false))
Write-Host "-> Wrote $ConfigFile"

# Validate config if kanata-cli.exe is available
if (Test-Path -LiteralPath $KanataCli) {
    Write-Host "-> Validating config with kanata-cli.exe --check"
    & $KanataCli --check --cfg $ConfigFile
    if ($LASTEXITCODE -ne 0) {
        throw "Kanata config check failed (exit $LASTEXITCODE)."
    }
}

# Write single-instance launcher script
$launcherContent = @"
`$ErrorActionPreference = 'Stop'
`$exe = '$KanataPath'
`$cfg = '$ConfigFile'
`$log = '$(Join-Path $ConfigDir 'startup.log')'

try {
    # Ensure only one Kanata instance runs at a time.
    Get-CimInstance Win32_Process -Filter "name='kanata.exe'" |
        ForEach-Object { Stop-Process -Id `$_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 400

    `$p = Start-Process -FilePath `$exe -ArgumentList @('--cfg', ('"' + `$cfg + '"')) -WorkingDirectory (Split-Path `$cfg) -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 2
    `$p.Refresh()
    if (`$p.HasExited) {
        throw "Kanata exited immediately with code `$(`$p.ExitCode)"
    }
    Add-Content -LiteralPath `$log -Value "`$(Get-Date -Format o) Started Kanata pid=`$(`$p.Id)"
} catch {
    Add-Content -LiteralPath `$log -Value "`$(Get-Date -Format o) ERROR: `$_"
    exit 1
}
"@
[System.IO.File]::WriteAllText($LauncherFile, $launcherContent, [System.Text.UTF8Encoding]::new($false))
Write-Host "-> Wrote $LauncherFile"

# Clean up legacy task if present
foreach ($old in @($LegacyTaskName, $TaskName)) {
    if (Get-ScheduledTask -TaskName $old -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $old -Confirm:$false
        Write-Host "-> Removed existing Scheduled Task '$old'"
    }
}

# Register Scheduled Task for current user logon
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$LauncherFile`""
$currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $currentUser
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -MultipleInstances IgnoreNew `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Description 'Kanata bilateral homerow mods' | Out-Null
Write-Host "-> Registered Scheduled Task '$TaskName'"

if (-not $NoStart) {
    Write-Host "-> Starting Kanata via Scheduled Task '$TaskName'"
    Start-ScheduledTask -TaskName $TaskName
    Start-Sleep -Seconds 3
    $procs = Get-Process -Name kanata -ErrorAction SilentlyContinue
    Write-Host "-> Running Kanata processes: $($procs.Count) (PID: $($procs.Id -join ', '))"
}
