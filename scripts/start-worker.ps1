# start-worker.ps1 - a thin shim over start-worker.sh beside it (#705): start a named worker session in its own git worktree,
# with the safety settings applied; its checks, gates, usage, output lines and exit codes live in start-worker.sh; read its
# header. This runs it in Git Bash (Windows; bash on PATH under pwsh on macOS / Linux) in the caller's current folder, every
# parameter given as start-worker.sh's option of the same words (-BriefFile -> --brief-file, -DryRun -> --dry-run ...).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start-worker.ps1 -Repo <project repo path> -Name "#12 worker: Fix login" -Branch 12-fix-login `
#       -Model opus -BriefFile brief.md -Safety <worker settings .json> -ReportTo <coordinator session> [-Contract <file>] ... [-DryRun]
# The .sh's own form (--repo <path> ... --dry-run) goes through unchanged, beside parameters too. Its stdout comes back as
# UTF-8 text lines as they are printed, its stderr as lines on stderr, its exit code as this script's; its stdin is empty;
# the console encoding is restored. No bash found (WSL's bash.exe is never taken): one line and exit 2.
[CmdletBinding(PositionalBinding = $false)]
param([string]$Repo, [string]$Name, [string]$Branch, [string]$Model, [string]$BriefFile, [string]$Safety, [string]$Mode, [string]$Base,
  [string]$LaunchFrom, [string]$ReportTo, [string]$WorktreeRoot, [switch]$DryRun, [string]$Effort, [string]$Contract, [string]$TesterCommit,
  [string]$TesterTests, [string]$AssistantDir, [string]$OwnerOk, [string]$Runs, [string]$Go, [string]$State,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$keys = 'Repo Name Branch Model BriefFile Safety Mode Base LaunchFrom ReportTo WorktreeRoot Effort Contract TesterCommit TesterTests AssistantDir OwnerOk Runs Go State' -split ' '
# what no parameter took: `--x` with the word after it and an unknown -x as they are, the words left by position
$opt = @(); $pos = @(); $r = @($Rest | Where-Object { $null -ne $_ })
for ($i = 0; $i -lt $r.Count; $i++) { if ($r[$i] -notlike '-*') { $pos += $r[$i]; continue }
  $opt += $r[$i]; if ($r[$i] -like '--*' -and $r[$i] -ne '--dry-run' -and $i + 1 -lt $r.Count) { $opt += $r[++$i] } }
$a = @(foreach ($k in $keys) { $v = "$($PSBoundParameters[$k])"; if (-not $PSBoundParameters.ContainsKey($k) -and $pos) { $v, $pos = $pos }
  if ($v) { '--' + ($k -creplace '(?<=[a-z])([A-Z])', '-$1').ToLowerInvariant(); $v } }) + $opt + @($pos | Where-Object { $null -ne $_ })
if ($DryRun) { $a += '--dry-run' }
$name = 'start-worker'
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
