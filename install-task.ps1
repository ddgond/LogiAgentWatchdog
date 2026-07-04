# install-task.ps1
# Registers the LogiAgentWatchdog scheduled task: runs hidden at logon of the
# current user (5s delay), no execution time limit, restarts itself if it
# fails. Re-run any time (e.g. after moving this folder); it overwrites the
# existing task. Uninstall with:
#   Unregister-ScheduledTask -TaskName LogiAgentWatchdog -Confirm:$false

$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$vbs = Join-Path $dir 'run-hidden.vbs'

$action  = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"{0}" //B //Nologo' -f $vbs)
$trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
# Short settle delay after logon; the watchdog's retry/backoff handles any
# launch flakiness while the device stack is still coming up.
$trigger.Delay = 'PT5S'
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask `
    -TaskName 'LogiAgentWatchdog' `
    -Action $action `
    -Trigger $trigger `
    -Settings $settings `
    -Description 'Keeps the Logi Options+ agent running so device mappings work from logon without opening the Options+ UI.' `
    -Force | Out-Null

Write-Host 'Scheduled task "LogiAgentWatchdog" registered (runs hidden at logon, 5s delay).'
