# watch-sessions.ps1 - a thin shim over watch-sessions.sh beside it (#705): watch the sessions a report is awaited from
# (#342); its list file, states, output lines, files and exit codes live in watch-sessions.sh; read its header. This runs
# it in Git Bash (Windows; bash on PATH under pwsh on macOS / Linux) in the caller's current folder: -List and -Interval
# (or the first two arguments) and every other parameter as watch-sessions.sh's option of the same words (-QuietMinutes ->
# --quiet-minutes, -EmptySeconds -> --empty-seconds, -AgentsTimeout -> --agents-timeout, -Once -> --once ...). Several lists
# (#861): one -List value, `|` between the files (-List "a.txt|b.txt" -> --list a.txt --list b.txt): PowerShell refuses -List
# twice, and under -File a comma list arrives as one string (a path may hold a comma); inside PowerShell an array (-List a,b) too.
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/watch-sessions.ps1 -List <file> [-Interval <s>] [-Once] ...
# Each line comes back as the .sh prints it (UTF-8 text lines, not held until its end), its stderr as lines on stderr, its
# exit code as this script's; its stdin is empty; the console encoding is restored. A background caller runs the .sh itself
# (`bash <core>/scripts/watch-sessions.sh`, TOOLKIT): stopping this shim leaves bash to end on its own. No bash found (WSL's
# bash.exe is never taken): one line and exit 2.
param([string[]]$List,[string]$Interval, [string]$QuietMinutes, [string]$QuietSeconds, [string]$LongMinutes, [string]$LongSeconds,
  [string]$EmptyMinutes, [string]$EmptySeconds, [string]$AgentsTimeout, [switch]$Once)
$name = 'watch-sessions'
# watch-sessions.sh's own option per parameter: its name in the kebab form (QuietMinutes -> --quiet-minutes)
$a = @(foreach ($k in 'List Interval QuietMinutes QuietSeconds LongMinutes LongSeconds EmptyMinutes EmptySeconds AgentsTimeout Once' -split ' ') {
  if (-not $PSBoundParameters.ContainsKey($k)) { continue }; $v = $PSBoundParameters[$k]; $o = '--' + ($k -creplace '(?<=[a-z])([A-Z])', '-$1').ToLowerInvariant()
  if ($v -is [Management.Automation.SwitchParameter]) { if ($v) { $o } } elseif ($k -eq 'List') { foreach ($x in $v -split '\|') { $o; "$x" } } else { $o; "$v" } })
# Git Bash: Claude Code's own setting, else the one beside git, else bash on PATH (as safety-guard.ps1 finds it)
$cand = @(); if ($env:CLAUDE_CODE_GIT_BASH_PATH) { $cand += $env:CLAUDE_CODE_GIT_BASH_PATH }
if ($env:OS -eq 'Windows_NT') { foreach ($g in @(Get-Command git -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })) {
  $cand += (Join-Path (Split-Path $g) '..\bin\bash.exe'), (Join-Path (Split-Path $g) '..\..\bin\bash.exe') } }
$cand += @(Get-Command bash -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
$bash = $null
foreach ($b in $cand) {
  if (-not $b -or -not (Test-Path -LiteralPath $b -PathType Leaf)) { continue }
  if ($env:OS -eq 'Windows_NT' -and $b -match '\\(system32|sysnative|WindowsApps)\\bash\.exe$') { continue }
  $bash = [IO.Path]::GetFullPath($b); break
}
if (-not $bash) { "${name}: no bash found to run $name.sh - install Git for Windows (Git Bash), or set CLAUDE_CODE_GIT_BASH_PATH"; exit 2 }
$psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $bash
# every argument quoted (Git Bash expands an unquoted * or ?), a quote and the backslashes before it escaped
$psi.Arguments = (@((Join-Path $PSScriptRoot "$name.sh").Replace('\', '/')) + $a | ForEach-Object { '"' + (("$_" -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }) -join ' '
$psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
$psi.StandardOutputEncoding = New-Object Text.UTF8Encoding $false; $psi.StandardErrorEncoding = $psi.StandardOutputEncoding
$psi.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
if ($env:OS -eq 'Windows_NT') {   # the .sh runs sed, awk and the like: Git's usr\bin on the child's PATH
  foreach ($d in @((Split-Path $bash), (Join-Path (Split-Path (Split-Path $bash)) 'usr\bin'))) {
    if (Test-Path -LiteralPath $d -PathType Container) { $psi.EnvironmentVariables['PATH'] = $d + [IO.Path]::PathSeparator + $psi.EnvironmentVariables['PATH'] } }
}
# this script's own output is written as UTF-8 whatever the console's code page; the caller's comes back on every way out
$enc0 = $null; try { $enc0 = [Console]::OutputEncoding; [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
# 5.1 writes the console's input encoding's BOM into a redirected stdin (code page 65001): no BOM while it starts
$ie = $null; try { $ie = [Console]::InputEncoding; [Console]::InputEncoding = New-Object Text.UTF8Encoding $false } catch { }
try {
  try { $p = [Diagnostics.Process]::Start($psi) } catch { "${name}: $bash did not start: $($_.Exception.Message)"; exit 2 }
  $te = $p.StandardError.ReadToEndAsync()
  try { $p.StandardInput.Close() } catch { }
  while ($null -ne ($l = $p.StandardOutput.ReadLine())) { $l }
  $p.WaitForExit(); $e = $te.Result
  if ($e) { foreach ($l in (($e -replace '\r?\n\z', '') -split '\r?\n')) { [Console]::Error.WriteLine($l) } }
  exit $p.ExitCode
} finally { if ($enc0) { try { [Console]::OutputEncoding = $enc0 } catch { } }; if ($ie) { try { [Console]::InputEncoding = $ie } catch { } } }
