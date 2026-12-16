# run-stats.ps1 - a thin shim over run-stats.sh beside it (#705): the forecast numbers, the task row and the limits, their
# rules, usage and output live in run-stats.sh; read its header. This runs it in Git Bash (Windows; bash on PATH under pwsh
# on macOS / Linux) in the caller's current folder. -File (or the first argument) is the run log; every other parameter
# becomes its option in run-stats.sh's order, whatever the caller's: --limits first; F --task N [--pr-json --waits --append];
# F --ratio | --kind K, --model M; F --per-run (-PrJson -> --pr-json, -Spend5h -> --spend-5h, -BlockTop -> --block-top ...).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/run-stats.ps1 <RUNS.tsv> [-Kind <k> -Model <m>] ...   (or pwsh -File)
# A value `-` goes as -PrJson:- (5.1 -File refuses a bare `-`): -PrJson, -Spend5h, -SpendWeek `-` give the pipeline ($input;
# under -File the redirected stdin, #479) to run-stats.sh's stdin; no pipeline: an empty stdin, never the console.
# Its stdout comes back as UTF-8 text lines, its stderr on stderr, its exit code as this script's; the console encoding is restored.
# No bash found (WSL's System32 bash.exe and its WindowsApps alias are never taken): one line and exit 2.
[CmdletBinding(PositionalBinding = $false)]param([string]$File, [string]$Kind, [string]$Model, [switch]$PerRun, [switch]$Ratio, [string]$Task, [string]$PrJson, [string]$Waits,
  [switch]$Append, [switch]$Limits, [string]$Status, [string]$Spend5h, [string]$SpendWeek, [string]$Prices,
  [string]$Prev5h, [string]$PrevWeek, [string]$Cap5h, [string]$CapWeek, [string]$Block, [string]$BlockTop, [string]$Now, [Parameter(ValueFromPipeline = $true)]$Piped, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$name = 'run-stats'; $in = $null; $opt = @(); $pos = @(); $r = @($Rest | Where-Object { $null -ne $_ })   # run-stats.sh's own `--x <word>` goes through as it is (#770)
for ($i = 0; $i -lt $r.Count; $i++) { if ($r[$i] -notlike '-?*') { $pos += $r[$i] } else { $opt += $r[$i]
    if ($r[$i] -like '--*' -and $r[$i] -notin '--append', '--ratio', '--per-run', '--limits' -and $i + 1 -lt $r.Count) { $opt += $r[++$i] } } }
foreach ($k in 'File Kind Model Task' -split ' ') { if ($pos -and -not $PSBoundParameters.ContainsKey($k)) { $PSBoundParameters[$k], $pos = $pos } }
if ((@($PrJson, $Spend5h, $SpendWeek) + $opt) -contains '-') { $in = -join @($input | ForEach-Object { "$_`n" }) }
$a = @(foreach ($k in 'Limits File Task PrJson Waits Append Ratio Kind Model PerRun Status Spend5h SpendWeek Prices Prev5h PrevWeek Cap5h CapWeek Block BlockTop Now' -split ' ') {
  if (-not $PSBoundParameters.ContainsKey($k)) { continue }; $v = $PSBoundParameters[$k]; $o = '--' + ($k -creplace '(?<=[a-z])(?=[A-Z0-9])', '-').ToLowerInvariant()
  if ($v -is [Management.Automation.SwitchParameter]) { if ($v) { $o } } elseif ($k -eq 'File') { "$v" } else { $o; "$v" } }) + $opt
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
  # stdin: the pipeline's text as UTF-8 when an option is `-`, else nothing; closed either way
  if ($in) { $y = (New-Object Text.UTF8Encoding $false).GetBytes($in); try { $p.StandardInput.BaseStream.Write($y, 0, $y.Length) } catch { } }
  try { $p.StandardInput.Close() } catch { }
  while ($null -ne ($l = $p.StandardOutput.ReadLine())) { $l }
  $p.WaitForExit(); $e = $te.Result
  if ($e) { foreach ($l in (($e -replace '\r?\n\z', '') -split '\r?\n')) { [Console]::Error.WriteLine($l) } }
  exit $p.ExitCode
} finally { if ($enc0) { try { [Console]::OutputEncoding = $enc0 } catch { } }; if ($ie) { try { [Console]::InputEncoding = $ie } catch { } } }
