# runs.ps1 - a thin shim over runs.sh beside it (#705): a run's row in the run log, the finished runs that have none and a
# task's worker rows; their rules, usage, output and exit codes live in runs.sh; read its header. This runs it in Git Bash
# (Windows; bash on PATH under pwsh on macOS / Linux) in the caller's current folder: the command (add, check, task) first,
# then every parameter as its option (-Log -> --log, -EstimateTime -> --estimate-time, -In -> --in, -Findings -> --findings ...;
# the switch -LaterRound -> --later-round, no value).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/runs.ps1 add|check|task -Log <RUNS.tsv> ...   (or pwsh -File)
# A value `-` goes as -Estimate:- -EstimateTime:- (Windows PowerShell 5.1 -File refuses a bare `-` value).
# Its stdout comes back as UTF-8 text lines, its stderr as lines on stderr ([Console]::Error), its exit code as this
# script's; its stdin is empty; the caller's console encoding is restored.
# No bash found (WSL's System32 bash.exe and its WindowsApps alias are never taken): one line and exit 2.
param([Parameter(Position = 0)][string]$Command, [string]$Log, [string]$Session, [string]$Task, [string]$Role,
  [string]$Kind, [string]$Model, [string]$Effort, [string]$Estimate, [string]$EstimateTime, [string]$Result,
  [string]$Date, [string]$In, [string]$Tokens, [string]$Root, [string]$Self, [string]$Since, [string]$Agent, [string]$Findings, [switch]$LaterRound)
$name = 'runs'
$a = @(foreach ($k in 'Command Log Session Task Role Kind Model Effort Estimate EstimateTime Result Date In Tokens Root Self Since Agent Findings LaterRound' -split ' ') {
  if (-not $PSBoundParameters.ContainsKey($k)) { continue }; $v = "$($PSBoundParameters[$k])"; $o = '--' + ($k -creplace '(?<=[a-z])(?=[A-Z])', '-').ToLowerInvariant()
  if ($k -eq 'Command') { $v } elseif ($k -eq 'LaterRound') { if ($LaterRound) { $o } } else { $o; $v } })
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
