# retro.ps1 - a thin shim over retro.sh beside it (#705): the weekly retro (procedures/RETRO.md); its rules, usage, output
# and exit codes live in retro.sh; read its header. This runs it in Git Bash (Windows; bash on PATH under pwsh on macOS /
# Linux) in the caller's current folder. -RunLog (or the first argument) is the run log; every other parameter becomes
# retro.sh's option of that name (-NoInsights -> --no-insights, -CheckCoreReport -> --check-core-report, -NewId -> --new-id
# ...) in retro.sh's order, whatever the caller's: --new-id, --check-core-report <f>, --check-public / --check-proposal <f>
# or the run log first, then the rest. retro.sh runs session-insights.sh itself.
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/retro.ps1 <RUNS.tsv> [-Week <d>] [-Project <dir>] ...   (or pwsh -File)
# Its stdout comes back as UTF-8 text lines, its stderr as lines on stderr, its exit code as this script's; its stdin is
# empty; the console encoding is restored. No bash found (WSL's bash.exe is never taken): one line and exit 2.
param([string]$RunLog, [string]$Week, [string]$Project, [string]$Journal, [string]$Escapes, [switch]$NoInsights,
  [switch]$Public, [string]$Id, [string]$CheckPublic, [string]$CheckProposal, [switch]$NewId,
  [switch]$CoreReport, [string]$Since, [string]$Features, [string]$CheckCoreReport)
$name = 'retro'
# retro.sh's own option per parameter, in its order ('' the run log, given as it is)
$map = [ordered]@{ NewId = '--new-id'; CheckCoreReport = '--check-core-report'; CheckPublic = '--check-public'; CheckProposal = '--check-proposal'
  RunLog = ''; Week = '--week'; Project = '--project'; Journal = '--journal'; Escapes = '--escapes'; NoInsights = '--no-insights'
  Public = '--public'; Id = '--id'; CoreReport = '--core-report'; Since = '--since'; Features = '--features' }
$a = @(foreach ($k in @($map.Keys)) { if (-not $PSBoundParameters.ContainsKey($k)) { continue }; $v = $PSBoundParameters[$k]; $o = $map[$k]
  if ($v -is [Management.Automation.SwitchParameter]) { if ($v) { $o } } elseif ($o) { $o; "$v" } else { "$v" } })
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
