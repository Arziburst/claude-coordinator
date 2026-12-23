# merge-queue.ps1 - a thin shim over merge-queue.sh beside it (#705): land approved PRs one at a time, in the order given
# (CORE section 4a), and the open PRs' status; its steps, usage, output lines and exit codes live in merge-queue.sh; read its
# header. This runs it in Git Bash (Windows; bash on PATH under pwsh on macOS / Linux) in the caller's current folder: the
# mode (land, status) first, -Pr a,b as its PRs a b in that order, -Shared and -Touches a,b as one --shared / --touches per
# item, every other parameter as merge-queue.sh's option of the same words (-OverBoundsOk -> --over-bounds-ok ...).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/merge-queue.ps1 land -Pr <pr>[@<approved sha>],... [-Method squash|merge|rebase]
#       [-Shared <glob>,...] [-Poll <s>] [-Timeout <min>] [-OverBoundsOk <pr>:<words>] [-NoVerdictOk <pr>:<words>] [-Runs <log>] [-State <folder>] [-DryRun]
#   ... status [-Shared <glob>,...] [-Touches <path or glob>,...]
# The .sh's own form (land 12@5f3e2a1 --method squash) goes through unchanged, beside parameters too. Its stdout comes back as
# UTF-8 text lines as they are printed, its stderr as lines on stderr, its exit code as this script's; its stdin is empty. In the
# background run the .sh itself (TOOLKIT *CI*): stopping this shim leaves bash to merge on. No bash found (WSL's is never taken): one line, exit 2.
[CmdletBinding(PositionalBinding = $false)]
param([string]$Mode, [string[]]$Pr, [string]$Method, [string[]]$Shared, [string[]]$Touches, [string]$Poll, [string]$Timeout,
  [string]$OverBoundsOk, [string]$NoVerdictOk, [string]$Runs, [switch]$DryRun, [switch]$NoWaitMain, [string]$State, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$name = 'merge-queue'
# what no parameter took: `--x` with the word after it and an unknown -x as they are, the words left by position
$opt = @(); $pos = @(); $r = @($Rest | Where-Object { $null -ne $_ })
for ($i = 0; $i -lt $r.Count; $i++) { if ($r[$i] -notlike '-*') { $pos += $r[$i]; continue }
  $opt += $r[$i]; if ($r[$i] -like '--*' -and $r[$i] -notin '--dry-run', '--no-wait-main' -and $i + 1 -lt $r.Count) { $opt += $r[++$i] } }
if (-not $Mode -and $pos) { $Mode, $pos = $pos }   # the mode: the first word, wherever given
function Split-Item($l) { @($l | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
$a = @(if ($Mode) { $Mode.ToLowerInvariant() }; Split-Item $Pr; $pos | Where-Object { $null -ne $_ }
  foreach ($k in 'Method Shared Touches Poll Timeout OverBoundsOk NoVerdictOk Runs State' -split ' ') { $o = '--' + ($k -creplace '(?<=[a-z])([A-Z])', '-$1').ToLowerInvariant()
    if ($k -in 'Shared', 'Touches') { foreach ($x in Split-Item $PSBoundParameters[$k]) { $o; $x } } elseif ($PSBoundParameters[$k]) { $o; $PSBoundParameters[$k] } }) + $opt
if ($DryRun) { $a += '--dry-run' }; if ($NoWaitMain) { $a += '--no-wait-main' }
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
