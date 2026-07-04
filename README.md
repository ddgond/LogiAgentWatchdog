# LogiAgentWatchdog

Fixes the class of Logi Options+ problems where your device customizations
(button/wheel mappings, gestures, DPI, ...) don't work until you open the
Logi Options+ app — often accompanied by "Failed to start backend" errors.

Typical symptom: a remapped control (e.g. an MX Master thumbwheel mapped to
volume) reverts to default behavior after every boot until Options+ is opened.

## Root cause

Logi Options+ settings are applied by a headless backend process,
`logioptionsplus_agent.exe` — the UI is just a configuration front-end. On
some machines nothing launches that agent at logon (no Run key, no scheduled
task), so it only starts when the UI spawns it, and that spawn is flaky
("Failed to start backend" until enough retries). The UI is never actually
needed; only the agent is.

This fixes any customization that stops working because the agent isn't
running. It won't help if the agent is running but misconfigured (wrong
profile, device not paired, etc.) — for that you still need the UI.

## What this does

`LogiAgentWatchdog.ps1` runs hidden at logon (scheduled task
`LogiAgentWatchdog`, 5s delay) and stays resident:

- starts the agent if it isn't running
- polls every 5s and revives it if it dies (agent startup is flaky and can
  exit immediately; the watchdog retries with exponential backoff starting at
  3s, capped at 1 minute)
- logs to `watchdog.log` next to the script (auto-truncated at 256 KB)
- mutex-guarded, so duplicate launches exit silently

## Install

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install-task.ps1
Start-ScheduledTask -TaskName LogiAgentWatchdog   # or just wait for next logon
```

No admin rights required; the task runs as the current user.

## Files

- `LogiAgentWatchdog.ps1` — the watchdog. Params: `-PollSeconds` (default 5),
  `-AgentPath` (default `%ProgramFiles%\LogiOptionsPlus\logioptionsplus_agent.exe`),
  `-RestartAtLaunch` (kill any existing agent on watchdog start and launch a
  fresh one — use if your machine resumes with an agent that is alive but no
  longer applying settings)
- `run-hidden.vbs` — launches the watchdog with no console flash
- `install-task.ps1` — registers/overwrites the scheduled task; safe to re-run

## Manage

```powershell
# status / logs
Get-ScheduledTask -TaskName LogiAgentWatchdog
Get-Content .\watchdog.log -Tail 20

# restart after editing the script (the watchdog runs detached from the task,
# so Stop-ScheduledTask does NOT kill it - kill the process directly)
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -match 'LogiAgentWatchdog' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-ScheduledTask -TaskName LogiAgentWatchdog

# uninstall
Unregister-ScheduledTask -TaskName LogiAgentWatchdog -Confirm:$false
```

Note: the scheduled task points at this directory — if you move the folder,
re-run `install-task.ps1` from the new location.
