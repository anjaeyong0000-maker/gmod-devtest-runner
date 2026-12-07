# Tests tools/Invoke-Devtest.ps1 by playing the server's part: wait for run.txt, then write
# a result.txt produced by the real runner (tests/make_result.lua). Needs luajit on PATH.
#   pwsh tests/tools_test.ps1      (or: powershell -File tests/tools_test.ps1)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$helper = Join-Path $root 'tools/Invoke-Devtest.ps1'
$maker = Join-Path $root 'tests/make_result.lua'
$shell = (Get-Process -Id $PID).Path
$script:pass = 0; $script:fail = 0
function Check($name, $got, $want) {
    if ("$got" -eq "$want") { $script:pass++ } else { $script:fail++; Write-Host "FAIL ${name}: expected '$want', got '$got'" }
}

# Runs the helper as a separate process, answers like a server would.
function Scenario([string]$tests, [string]$answer, [int]$timeout = 20) {
    $data = Join-Path ([System.IO.Path]::GetTempPath()) ("devtest_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $data | Out-Null
    $out = Join-Path $data 'out.txt'
    $p = Start-Process -FilePath $shell -PassThru -NoNewWindow -RedirectStandardOutput $out -RedirectStandardError (Join-Path $data 'err.txt') `
        -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$helper`"", '-DataDir', "`"$data`"", '-Tests', "`"$tests`"", '-TimeoutSec', $timeout, '-PollMs', 200)
    $null = $p.Handle # Windows PowerShell 5.1 only reports ExitCode if the handle was read
    $run = Join-Path $data 'devtest/run.txt'
    for ($i = 0; $i -lt 100 -and -not (Test-Path $run); $i++) { Start-Sleep -Milliseconds 100 }
    $got = if (Test-Path $run) { ([System.IO.File]::ReadAllText($run)).Trim() } else { '' }
    Remove-Item $run -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 1100
    $res = Join-Path $data 'devtest/result.txt'
    $specs = @()
    if ($answer -eq 'real') { $specs = $got -split ' ' }
    if ($answer -eq 'other') { $specs = @('fx_ok') }
    if ($specs.Count -gt 0) {
        $text = & luajit $maker x @specs | Out-String
        [System.IO.File]::WriteAllText($res, $text)
    }
    $p.WaitForExit()
    $result = [pscustomobject]@{ Run = $got; Code = $p.ExitCode; Out = (Get-Content $out -Raw); Err = (Get-Content (Join-Path $data 'err.txt') -Raw) }
    if ($env:DEVTEST_ECHO -eq '1') { Write-Host $result.Out $result.Err }
    Remove-Item -Recurse -Force $data
    return $result
}

$r = Scenario 'fx_ok fx_skip' 'real'
Check 'passing run: run.txt content' $r.Run 'fx_ok fx_skip'
Check 'passing run: exit 0' $r.Code 0
Check 'passing run: result printed' ($r.Out -match 'SUMMARY pass=1 fail=0.*skip=1') $true

$r = Scenario 'fx_ok,fx_bad' 'real'
Check 'commas accepted' $r.Run 'fx_ok fx_bad'
Check 'failing run: exit 1' $r.Code 1

$r = Scenario 'nope' 'real'
Check 'unknown test: exit 1' $r.Code 1

$r = Scenario 'fx_skip' 'other' 3
Check "someone else's result is not taken: exit 2" $r.Code 2

$r = Scenario 'fx_ok' 'none' 2
Check 'no answer: exit 2' $r.Code 2

$r = Scenario 'fx_ok;rm' 'none' 2
Check 'bad characters rejected: exit 2' $r.Code 2
Check 'bad characters: no run.txt written' $r.Run ''

Write-Host "$($script:pass) passed, $($script:fail) failed"
if ($script:fail -ne 0) { exit 1 }
