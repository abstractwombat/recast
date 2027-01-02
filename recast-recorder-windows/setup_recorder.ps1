#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Recast Windows Recorder Setup Script
.DESCRIPTION
    Installs and configures the Recast Windows Recorder application.
    Run this script as Administrator on the target Windows 10/11 machine.

    If the installed recorder is running, it is stopped while files are copied.

    The script also offers a scheduled task named "RecastWindowsRecorder". The task
    opens the recorder when you log on to Windows. It does not schedule recordings,
    and it does not run until you log on, so after a reboot the recorder stays
    offline until then. Without the task, you must open the recorder yourself.
.PARAMETER SkipScheduledTask
    Do not create or change the task that opens the recorder at logon.
.NOTES
    Prerequisites that must be installed manually:
    - .NET 8.0 SDK or Runtime: https://dotnet.microsoft.com/download/dotnet/8.0
    - Google Chrome (stable)
    - TightVNC Server (optional, for remote control)
#>

param(
    [switch]$SkipBuild,
    [switch]$SkipFirewall,
    [switch]$SkipScheduledTask,
    [string]$InstallPath = "C:\Program Files\Recast\WindowsRecorder"
)

$ErrorActionPreference = "Stop"

# Script location
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Recast Windows Recorder Setup" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

# Check for Administrator privileges
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "ERROR: This script must be run as Administrator." -ForegroundColor Red
    Write-Host "Right-click PowerShell and select 'Run as Administrator'" -ForegroundColor Yellow
    exit 1
}

# Load defaults from existing config if present
$ConfigFile = Join-Path $InstallPath "appsettings.json"
$DefaultRecorderId = ""
$DefaultRecorderHostname = ""
$DefaultManagerUrl = ""
$DefaultVncPort = 5900

if (Test-Path $ConfigFile) {
    Write-Host "Found existing config at $ConfigFile, loading defaults..." -ForegroundColor Green
    try {
        $existingConfig = Get-Content $ConfigFile -Raw | ConvertFrom-Json
        $DefaultRecorderId = $existingConfig.Recorder.RecorderId
        $DefaultRecorderHostname = $existingConfig.Recorder.RecorderHostname
        $DefaultManagerUrl = $existingConfig.Recorder.ManagementServerUrl
        if ($existingConfig.Recorder.VncPort) { $DefaultVncPort = $existingConfig.Recorder.VncPort }
    } catch {
        Write-Host "Warning: Could not parse existing config" -ForegroundColor Yellow
    }
}

# Get configuration from user
Write-Host ""
Write-Host "Configuration" -ForegroundColor Yellow
Write-Host "-------------" -ForegroundColor Yellow

# Management Server URL
if ($DefaultManagerUrl) {
    $prompt = "Enter management server URL [$DefaultManagerUrl]"
} else {
    $prompt = "Enter management server URL (e.g., http://192.168.0.150:5000)"
}
$ManagementServerUrl = Read-Host $prompt
if ([string]::IsNullOrWhiteSpace($ManagementServerUrl)) {
    $ManagementServerUrl = $DefaultManagerUrl
}
if ([string]::IsNullOrWhiteSpace($ManagementServerUrl)) {
    Write-Host "ERROR: Management server URL is required" -ForegroundColor Red
    exit 1
}

# Recorder Hostname
$defaultHostname = if ($DefaultRecorderHostname) { $DefaultRecorderHostname } else { $env:COMPUTERNAME }
$RecorderHostname = Read-Host "Enter this recorder's hostname [$defaultHostname]"
if ([string]::IsNullOrWhiteSpace($RecorderHostname)) {
    $RecorderHostname = $defaultHostname
}

# Recorder ID
$defaultId = if ($DefaultRecorderId) { $DefaultRecorderId } else { "windows-$($RecorderHostname.ToLower())" }
$RecorderId = Read-Host "Enter recorder ID [$defaultId]"
if ([string]::IsNullOrWhiteSpace($RecorderId)) {
    $RecorderId = $defaultId
}

# VNC Port
$VncPort = Read-Host "Enter VNC port [$DefaultVncPort]"
if ([string]::IsNullOrWhiteSpace($VncPort)) {
    $VncPort = $DefaultVncPort
}
$VncPort = [int]$VncPort

Write-Host ""
Write-Host "Configuration Summary:" -ForegroundColor Green
Write-Host "  Management Server: $ManagementServerUrl"
Write-Host "  Recorder Hostname: $RecorderHostname"
Write-Host "  Recorder ID: $RecorderId"
Write-Host "  VNC Port: $VncPort"
Write-Host "  Install Path: $InstallPath"
Write-Host ""

$confirm = Read-Host "Continue? (Y/n)"
if ($confirm -eq "n" -or $confirm -eq "N") {
    Write-Host "Setup cancelled." -ForegroundColor Yellow
    exit 0
}

# Step 1: Check prerequisites
Write-Host ""
Write-Host "Checking prerequisites..." -ForegroundColor Cyan

# Check .NET SDK/Runtime
$dotnetVersion = $null
try {
    $dotnetVersion = & dotnet --version 2>$null
} catch {}

if (-not $dotnetVersion) {
    Write-Host "ERROR: .NET SDK/Runtime not found." -ForegroundColor Red
    Write-Host "Please install .NET 8.0 SDK from: https://dotnet.microsoft.com/download/dotnet/8.0" -ForegroundColor Yellow
    exit 1
}
Write-Host "  .NET version: $dotnetVersion" -ForegroundColor Green

# Check if .NET 8.0 runtime is available
$runtimes = & dotnet --list-runtimes 2>$null
if ($runtimes -notmatch "Microsoft\.WindowsDesktop\.App 8\.") {
    Write-Host "NOTE: .NET 8.0 Windows Desktop Runtime not detected in current session." -ForegroundColor Yellow
    Write-Host "If you just installed .NET, you may need to reboot or open a new shell." -ForegroundColor Yellow
    Write-Host "Download from: https://dotnet.microsoft.com/download/dotnet/8.0" -ForegroundColor Yellow
    Write-Host "" 
    Write-Host "Continuing with setup - the runtime may already be installed." -ForegroundColor Cyan
}

# Check Chrome
$chromePaths = @(
    "${env:ProgramFiles}\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "${env:LocalAppData}\Google\Chrome\Application\chrome.exe"
)
$chromeFound = $false
foreach ($path in $chromePaths) {
    if (Test-Path $path) {
        $chromeFound = $true
        Write-Host "  Chrome found: $path" -ForegroundColor Green
        break
    }
}
if (-not $chromeFound) {
    Write-Host "WARNING: Google Chrome not found in standard locations." -ForegroundColor Yellow
    Write-Host "Please install Chrome from: https://www.google.com/chrome/" -ForegroundColor Yellow
}

# Check TightVNC (optional)
$vncPaths = @(
    "${env:ProgramFiles}\TightVNC\tvnserver.exe",
    "${env:ProgramFiles(x86)}\TightVNC\tvnserver.exe"
)
$vncFound = $false
foreach ($path in $vncPaths) {
    if (Test-Path $path) {
        $vncFound = $true
        Write-Host "  TightVNC found: $path" -ForegroundColor Green
        break
    }
}
if (-not $vncFound) {
    Write-Host "  TightVNC not found (optional - needed for remote control)" -ForegroundColor Yellow
}

# Step 2: Build the application
Write-Host ""
Write-Host "Building application..." -ForegroundColor Cyan

if (-not $SkipBuild) {
    $projectPath = Join-Path $ScriptDir "Recast.WindowsRecorder.csproj"
    if (-not (Test-Path $projectPath)) {
        Write-Host "ERROR: Project file not found at $projectPath" -ForegroundColor Red
        exit 1
    }
    
    Push-Location $ScriptDir
    try {
        Write-Host "  Restoring packages..."
        & dotnet restore
        if ($LASTEXITCODE -ne 0) { throw "dotnet restore failed" }
        
        Write-Host "  Building Release configuration..."
        & dotnet publish -c Release -o "$ScriptDir\publish" --self-contained false
        if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed" }
        
        Write-Host "  Build successful!" -ForegroundColor Green
    } catch {
        Write-Host "ERROR: Build failed: $_" -ForegroundColor Red
        exit 1
    } finally {
        Pop-Location
    }
} else {
    Write-Host "  Skipping build (--SkipBuild specified)" -ForegroundColor Yellow
}

# Step 3: Create installation directory
Write-Host ""
Write-Host "Creating installation directory..." -ForegroundColor Cyan

if (-not (Test-Path $InstallPath)) {
    New-Item -ItemType Directory -Path $InstallPath -Force | Out-Null
    Write-Host "  Created: $InstallPath" -ForegroundColor Green
} else {
    Write-Host "  Directory exists: $InstallPath" -ForegroundColor Green
}

# Create recordings directory
$recordingsPath = Join-Path $InstallPath "recordings"
if (-not (Test-Path $recordingsPath)) {
    New-Item -ItemType Directory -Path $recordingsPath -Force | Out-Null
    Write-Host "  Created: $recordingsPath" -ForegroundColor Green
}

# Create logs directory
$logsPath = Join-Path $InstallPath "logs"
if (-not (Test-Path $logsPath)) {
    New-Item -ItemType Directory -Path $logsPath -Force | Out-Null
    Write-Host "  Created: $logsPath" -ForegroundColor Green
}

# Grant Users group write access to recordings and logs directories
# This allows the app to run without admin privileges
Write-Host "  Setting directory permissions..." -ForegroundColor Cyan
try {
    $acl = Get-Acl $recordingsPath
    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule("Users", "Modify", "ContainerInherit,ObjectInherit", "None", "Allow")
    $acl.SetAccessRule($rule)
    Set-Acl $recordingsPath $acl
    Write-Host "  Granted Users write access to recordings directory" -ForegroundColor Green
    
    $acl = Get-Acl $logsPath
    $acl.SetAccessRule($rule)
    Set-Acl $logsPath $acl
    Write-Host "  Granted Users write access to logs directory" -ForegroundColor Green
    
    # Also grant write access to the main install directory for appsettings updates
    $acl = Get-Acl $InstallPath
    $acl.SetAccessRule($rule)
    Set-Acl $InstallPath $acl
    Write-Host "  Granted Users write access to install directory" -ForegroundColor Green
} catch {
    Write-Host "  WARNING: Could not set directory permissions: $_" -ForegroundColor Yellow
    Write-Host "  You may need to run the application as Administrator" -ForegroundColor Yellow
}

# Step 4: Copy files
Write-Host ""
Write-Host "Copying application files..." -ForegroundColor Cyan

$publishPath = Join-Path $ScriptDir "publish"
if (-not (Test-Path $publishPath)) {
    Write-Host "ERROR: Publish folder not found. Run without -SkipBuild first." -ForegroundColor Red
    exit 1
}

# Stop the installed recorder so its files can be replaced
$exePath = Join-Path $InstallPath "Recast.WindowsRecorder.exe"
$running = @(Get-Process -Name "Recast.WindowsRecorder" -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exePath })
$wasRunning = $running.Count -gt 0
if ($wasRunning) {
    # An ffmpeg child process means a recording is being captured or finalized
    $ffmpeg = @(Get-CimInstance Win32_Process -Filter "Name='ffmpeg.exe'" |
        Where-Object { $running.Id -contains $_.ParentProcessId } |
        ForEach-Object { Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue })
    $busy = $ffmpeg.Count -gt 0
    try {
        if ((Invoke-RestMethod "http://localhost:5001/status" -TimeoutSec 5).status -eq "RECORDING") { $busy = $true }
    } catch {}

    if ($busy) {
        Write-Host "  WARNING: The recorder is busy. Stopping it now will interrupt the current recording." -ForegroundColor Yellow
        $stopNow = Read-Host "  Stop it anyway? (y/N)"
        if ($stopNow -ne "y") {
            Write-Host "Setup cancelled. The installed recorder was not changed." -ForegroundColor Yellow
            exit 0
        }
    }

    Write-Host "  Stopping the running recorder..."
    foreach ($proc in $running) {
        $closing = $proc.CloseMainWindow()
        if (-not $closing -or -not $proc.WaitForExit(30000)) {
            Write-Host "  Recorder did not close by itself, forcing it to stop..." -ForegroundColor Yellow
            & taskkill.exe /PID $proc.Id /T /F | Out-Null
            if (-not $proc.WaitForExit(10000)) {
                Write-Host "ERROR: Could not stop the recorder. Close it and run setup again." -ForegroundColor Red
                exit 1
            }
        }
    }
    # The recorder can exit without stopping ffmpeg
    $ffmpeg | Where-Object { -not $_.HasExited } | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Host "  Recorder stopped" -ForegroundColor Green
}

# Copy all files EXCEPT appsettings.json
Copy-Item -Path "$publishPath\*" -Destination $InstallPath -Recurse -Force -Exclude "appsettings.json"
Write-Host "  Copied application files to $InstallPath" -ForegroundColor Green

# Handle the JSON Merge logic
$sourceConfig = "$publishPath\appsettings.json"
$destConfig   = "$InstallPath\appsettings.json"
Write-Host "Merging appsettings.json..." -ForegroundColor Cyan

# Note: removed -AsHashtable for compatibility with PowerShell 5.1
$sourceJson = Get-Content $sourceConfig -Raw | ConvertFrom-Json
$destJson = if (Test-Path $destConfig) { Get-Content $destConfig -Raw | ConvertFrom-Json } else { $null }

# Priority (lowest to highest): source defaults, existing installed values, values entered above.
# The ordered dictionary preserves the source's key order.
$mergedRecorder = [ordered]@{}
foreach ($prop in $sourceJson.Recorder.PSObject.Properties) {
    $mergedRecorder[$prop.Name] = $prop.Value
    if ($destJson -and $destJson.Recorder.PSObject.Properties.Name -notcontains $prop.Name) {
        Write-Host "  Adding new setting: $($prop.Name)" -ForegroundColor Green
    }
}
if ($destJson) {
    foreach ($prop in $destJson.Recorder.PSObject.Properties) {
        $mergedRecorder[$prop.Name] = $prop.Value
    }
}
$mergedRecorder["ManagementServerUrl"] = $ManagementServerUrl
$mergedRecorder["RecorderId"] = $RecorderId
$mergedRecorder["RecorderHostname"] = $RecorderHostname
$mergedRecorder["VncPort"] = $VncPort

# Save the file (Depth 10 ensures nested objects aren't cut off)
@{ Recorder = $mergedRecorder } | ConvertTo-Json -Depth 10 | Set-Content $destConfig
Write-Host "  Saved configuration to $destConfig" -ForegroundColor Green

# Step 6: Configure firewall
Write-Host ""
Write-Host "Configuring Windows Firewall..." -ForegroundColor Cyan

if (-not $SkipFirewall) {
    try {
        # Remove existing rules if they exist
        Get-NetFirewallRule -DisplayName "Recast Recorder*" -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
        
        # Add inbound rule for the recorder web server (port 5001)
        New-NetFirewallRule -DisplayName "Recast Recorder Web Server" `
            -Direction Inbound -Protocol TCP -LocalPort 5001 `
            -Action Allow -Profile Any `
            -Description "Allow inbound connections to Recast Windows Recorder web server" | Out-Null
        Write-Host "  Added firewall rule for port 5001 (Web Server)" -ForegroundColor Green
        
        # Add inbound rule for VNC
        New-NetFirewallRule -DisplayName "Recast Recorder VNC" `
            -Direction Inbound -Protocol TCP -LocalPort 5900-5999 `
            -Action Allow -Profile Any `
            -Description "Allow inbound VNC connections for Recast Recorder" | Out-Null
        Write-Host "  Added firewall rule for ports 5900-5999 (VNC)" -ForegroundColor Green
    } catch {
        Write-Host "  WARNING: Could not configure firewall: $_" -ForegroundColor Yellow
    }
} else {
    Write-Host "  Skipping firewall configuration (--SkipFirewall specified)" -ForegroundColor Yellow
}

# Step 7: Start the recorder automatically at logon (optional)
Write-Host ""
Write-Host "Automatic start at logon..." -ForegroundColor Cyan

$taskName = "RecastWindowsRecorder"
$currentUser = "$env:USERDOMAIN\$env:USERNAME"
$existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue

if (-not $SkipScheduledTask) {
    Write-Host "  Setup can add a Windows scheduled task named '$taskName'."
    Write-Host "  - What it does: opens the recorder when $currentUser logs on to Windows."
    Write-Host "  - What it does not do: schedule recordings. Those come from the management server."
    Write-Host "  - After a reboot, the recorder stays offline until $currentUser logs on."
    Write-Host "  - Without it, you must open the recorder yourself after each logon."
    Write-Host ""

    if ($existingTask) {
        # Priorities 4-6 are normal; the Task Scheduler default of 7 is below normal
        $taskSettings = $existingTask.Settings
        if ($taskSettings.Priority -gt 6 -or $taskSettings.DisallowStartIfOnBatteries -or $taskSettings.StopIfGoingOnBatteries) {
            Write-Host "  The task is already installed, but with older settings: it can run the recorder at" -ForegroundColor Yellow
            Write-Host "  below-normal priority or stop it on battery power. Updating is recommended." -ForegroundColor Yellow
            $installTask = (Read-Host "  Update the task? (Y/n)") -ne "n"
        } else {
            Write-Host "  The task is already installed and up to date." -ForegroundColor Green
            $installTask = (Read-Host "  Recreate it anyway? (y/N)") -eq "y"
        }
    } else {
        $installTask = (Read-Host "  Open the recorder automatically at logon? (Y/n)") -ne "n"
    }

    if ($installTask) {
        try {
            $action = New-ScheduledTaskAction -Execute $exePath -WorkingDirectory $InstallPath
            $logonTrigger = New-ScheduledTaskTrigger -AtLogOn -User $currentUser
            $principal = New-ScheduledTaskPrincipal -UserId $currentUser -LogonType Interactive -RunLevel Limited
            $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Seconds 0) `
                -Priority 5 -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

            # -Force replaces an existing task
            $existingTask = Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $logonTrigger -Principal $principal -Settings $settings -Force `
                -Description "Opens the Recast Windows Recorder when $currentUser logs on. Does not schedule recordings."

            Write-Host "  Task installed. The recorder will open when $currentUser logs on." -ForegroundColor Green
        } catch {
            Write-Host "  WARNING: Could not install the task: $_" -ForegroundColor Yellow
            Write-Host "  You can open the recorder manually or add a shortcut to your Startup folder." -ForegroundColor Yellow
        }
    } elseif ($existingTask) {
        Write-Host "  Keeping the existing task unchanged." -ForegroundColor Green
    } else {
        Write-Host "  Task not installed. Open the recorder yourself after each logon." -ForegroundColor Yellow
    }
} else {
    Write-Host "  Skipped (-SkipScheduledTask specified). No task was created or changed." -ForegroundColor Yellow
}

# Start through the task so the recorder does not inherit this script's Administrator rights
if ($existingTask) {
    $startNow = if ($wasRunning) { "y" } else { Read-Host "  Start the recorder now? (Y/n)" }
    if ($startNow -ne "n") {
        try {
            Start-ScheduledTask -TaskName $taskName
            $started = $false
            for ($i = 0; $i -lt 10 -and -not $started; $i++) {
                Start-Sleep -Seconds 1
                $started = @(Get-Process -Name "Recast.WindowsRecorder" -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exePath }).Count -gt 0
            }
            if (-not $started) { throw "the recorder process did not appear" }
            Write-Host "  Recorder started" -ForegroundColor Green
        } catch {
            Write-Host "  WARNING: Could not start the recorder: $_" -ForegroundColor Yellow
            Write-Host "  Open it from the 'Recast Recorder' desktop shortcut." -ForegroundColor Yellow
        }
    }
} elseif ($wasRunning) {
    Write-Host "  NOTE: Setup stopped the recorder. Open it again from the 'Recast Recorder' desktop shortcut." -ForegroundColor Yellow
}

# Step 8: Create desktop shortcut
Write-Host ""
Write-Host "Creating shortcuts..." -ForegroundColor Cyan

$desktopPath = [Environment]::GetFolderPath("CommonDesktopDirectory")
$shortcutPath = Join-Path $desktopPath "Recast Recorder.lnk"
$exePath = Join-Path $InstallPath "Recast.WindowsRecorder.exe"

try {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $exePath
    $shortcut.WorkingDirectory = $InstallPath
    $shortcut.Description = "Recast Windows Recorder"
    $shortcut.Save()
    Write-Host "  Created desktop shortcut: $shortcutPath" -ForegroundColor Green
} catch {
    Write-Host "  WARNING: Could not create desktop shortcut: $_" -ForegroundColor Yellow
}

# Create Start Menu shortcut
$startMenuPath = [Environment]::GetFolderPath("CommonPrograms")
$startMenuFolder = Join-Path $startMenuPath "Recast"
if (-not (Test-Path $startMenuFolder)) {
    New-Item -ItemType Directory -Path $startMenuFolder -Force | Out-Null
}
$startMenuShortcut = Join-Path $startMenuFolder "Recast Recorder.lnk"

try {
    $shortcut = $shell.CreateShortcut($startMenuShortcut)
    $shortcut.TargetPath = $exePath
    $shortcut.WorkingDirectory = $InstallPath
    $shortcut.Description = "Recast Windows Recorder"
    $shortcut.Save()
    Write-Host "  Created Start Menu shortcut" -ForegroundColor Green
} catch {
    Write-Host "  WARNING: Could not create Start Menu shortcut: $_" -ForegroundColor Yellow
}

# Done!
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Setup Complete!" -ForegroundColor Green
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Installation Summary:" -ForegroundColor Yellow
Write-Host "  Install Path: $InstallPath"
Write-Host "  Config File: $destConfig"
Write-Host "  Recordings: $recordingsPath"
Write-Host ""
Write-Host "Next Steps:" -ForegroundColor Yellow
Write-Host ""
Write-Host "1. Starting the recorder:"
if ($existingTask) {
    Write-Host "   - It opens automatically at logon (scheduled task '$taskName')."
    Write-Host "   - Turn that off: Disable-ScheduledTask -TaskName $taskName"
} else {
    Write-Host "   - It does not open automatically. Run setup again to add the logon task."
}
Write-Host "   - Open it yourself: use the 'Recast Recorder' desktop shortcut"
Write-Host ""
Write-Host "2. Access the control UI:"
Write-Host "   - http://localhost:5001/control"
Write-Host ""
Write-Host "3. Optional - Install additional components:"
Write-Host "   - FFmpeg: https://ffmpeg.org/download.html (add to PATH)"
Write-Host "   - VB-Audio Virtual Cable: https://vb-audio.com/Cable/"
Write-Host "   - TightVNC Server: https://www.tightvnc.com/download.php"
Write-Host ""
