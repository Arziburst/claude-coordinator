# agents-list.ps1 - a thin shim over agents-list.sh beside it (#706): the one parser of `claude agents --json [--all]`; its
# columns, rules and exit codes live in agents-list.sh; read its header. This runs it in Git Bash (Windows; bash on PATH under
# pwsh on macOS / Linux) in the caller's current folder: -From <file|-> -> --from, -All -> --all.
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/agents-list.ps1 [-From <file>] [-All]   (or pwsh -File)
# A value `-` goes as -From:- (5.1 -File refuses a bare `-`): the pipeline ($input; under -File the redirected stdin) goes to
# agents-list.sh's stdin; else its stdin is empty. The .sh's own form (--from <file>) goes through unchanged. Its stdout comes
# back as UTF-8 text lines, its stderr on stderr, its exit code as this script's; the console encoding is restored.
# No bash found (WSL's bash.exe is never taken): one line and exit 2.
[CmdletBinding(PositionalBinding = $false)]
param([string]$From, [switch]$All, [Parameter(ValueFromPipeline = $true)]$Piped, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$name = 'agents-list'; $in = $null; $opt = @(); $r = @($Rest | Where-Object { $null -ne $_ })
for ($i = 0; $i -lt $r.Count; $i++) { $opt += $r[$i]; if ($r[$i] -eq '--from' -and $i + 1 -lt $r.Count) { $opt += $r[++$i] } }
$a = @(); if ($PSBoundParameters.ContainsKey('From')) { $a += '--from', "$From" }; if ($All) { $a += '--all' }; $a += $opt
if ($a -contains '-') { $in = -join @($input | ForEach-Object { "$_`n" }) }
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
  # stdin: the pipeline's text as UTF-8 when the file is `-`, else nothing; closed either way
  if ($in) { $y = (New-Object Text.UTF8Encoding $false).GetBytes($in); try { $p.StandardInput.BaseStream.Write($y, 0, $y.Length) } catch { } }
  try { $p.StandardInput.Close() } catch { }
  while ($null -ne ($l = $p.StandardOutput.ReadLine())) { $l }
  $p.WaitForExit(); $e = $te.Result
  if ($e) { foreach ($l in (($e -replace '\r?\n\z', '') -split '\r?\n')) { [Console]::Error.WriteLine($l) } }
  exit $p.ExitCode
} finally { if ($enc0) { try { [Console]::OutputEncoding = $enc0 } catch { } }; if ($ie) { try { [Console]::InputEncoding = $ie } catch { } } }
