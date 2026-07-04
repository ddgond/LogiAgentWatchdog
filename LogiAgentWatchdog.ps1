# LogiAgentWatchdog.ps1
# Keeps logioptionsplus_agent.exe running at all times.
#
# The agent is the headless Logi Options+ backend that actually applies your
# device settings (button/wheel mappings, gestures, DPI, etc.). The Options+
# UI is only a configuration front-end. On some machines nothing launches the
# agent at logon, so device customizations silently stop working until the UI
# is opened and (flakily) spawns it - often after several "Failed to start
# backend" errors. This watchdog removes the UI from the equation.
#
# Runs as a hidden resident process (via the scheduled task registered by
# install-task.ps1):
#   - starts the agent if it is not running
#   - re-checks every $PollSeconds and restarts it if it died
#   - exponential backoff if the agent keeps crashing
#
# -RestartAtLaunch : kill any existing agent on watchdog start and launch a
#                    fresh one. Use if your machine resumes with an agent
#                    that is alive but no longer applying settings.

param(
    [switch]$RestartAtLaunch,
    [int]$PollSeconds = 5,
    [string]$AgentPath = (Join-Path $env:ProgramFiles 'LogiOptionsPlus\logioptionsplus_agent.exe')
)

$LogPath     = Join-Path $PSScriptRoot 'watchdog.log'
$MaxLogBytes = 262144

function Write-Log([string]$Message) {
    try {
        if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt $MaxLogBytes) {
            Get-Content $LogPath -Tail 200 | Set-Content $LogPath
        }
        $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message
        Add-Content -Path $LogPath -Value $line
    } catch { }
}

function Get-Agent {
    Get-Process -Name 'logioptionsplus_agent' -ErrorAction SilentlyContinue
}

function Start-Agent {
    Start-Process -FilePath $AgentPath -WorkingDirectory (Split-Path $AgentPath)
}

# Single-instance guard: exit quietly if another watchdog is already running.
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\LogiAgentWatchdog', [ref]$created)
if (-not $created) { exit 0 }

Write-Log "--- Watchdog started (pid $PID, RestartAtLaunch=$RestartAtLaunch, PollSeconds=$PollSeconds)"

if (-not (Test-Path $AgentPath)) {
    Write-Log "ERROR: agent executable not found at $AgentPath - exiting."
    exit 1
}

if ($RestartAtLaunch) {
    $existing = Get-Agent
    if ($existing) {
        Write-Log "RestartAtLaunch: stopping existing agent (pid $($existing.Id -join ', '))."
        $existing | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    }
}

$initial = Get-Agent
if ($initial) {
    Write-Log "Agent already running (pid $($initial.Id -join ', ')); monitoring."
}

$consecutiveFailures = 0
while ($true) {
    $agent = Get-Agent
    if (-not $agent) {
        Write-Log 'Agent not running - starting it.'
        try {
            Start-Agent
            Start-Sleep -Seconds 5
            $agent = Get-Agent
            if ($agent) {
                Write-Log "Agent started successfully (pid $($agent.Id -join ', '))."
                $consecutiveFailures = 0
            } else {
                $consecutiveFailures++
                Write-Log "Agent exited right after start (consecutive failure #$consecutiveFailures)."
            }
        } catch {
            $consecutiveFailures++
            Write-Log "Failed to launch agent: $_ (consecutive failure #$consecutiveFailures)"
        }
        if ($consecutiveFailures -gt 0) {
            $backoff = [int][Math]::Min(60, 3 * [Math]::Pow(2, $consecutiveFailures - 1))
            Write-Log "Backing off $backoff seconds before retry."
            Start-Sleep -Seconds $backoff
            continue
        }
    }
    Start-Sleep -Seconds $PollSeconds
}
