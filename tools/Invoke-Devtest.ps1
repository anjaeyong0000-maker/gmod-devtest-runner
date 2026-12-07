<#
.SYNOPSIS
  Requests a gmod-devtest-runner run and waits for the result.

.DESCRIPTION
  Writes the test names to <DataDir>/devtest/run.txt, waits until the server writes a
  matching result.txt, prints it and exits with:
    0  every test passed or was skipped
    1  at least one FAIL, ERROR, TIMEOUT, ABORTED or unknown test
    2  no result arrived in time (the server may be down or busy)

.EXAMPLE
  ./tools/Invoke-Devtest.ps1 -DataDir C:\srcds\garrysmod\data -Tests example_sanity,example_timer

.EXAMPLE
  ./tools/Invoke-Devtest.ps1 -DataDir C:\srcds\garrysmod\data -Tests 'example_*' -TimeoutSec 120
#>
param(
    [Parameter(Mandatory = $true)][string]$DataDir,
    [Parameter(Mandatory = $true)][string[]]$Tests,
    [int]$TimeoutSec = 900,
    [int]$PollMs = 500
)

$ErrorActionPreference = 'Stop'
$dir = Join-Path $DataDir 'devtest'
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
$runFile = Join-Path $dir 'run.txt'
$resultFile = Join-Path $dir 'result.txt'

$specs = ($Tests | ForEach-Object { $_ -split '[\s,]+' } | Where-Object { $_ -ne '' }) -join ' '
if ($specs -notmatch '^[\w\* ]+$') { [Console]::Error.WriteLine("Test names may only use letters, digits, _ and *: $specs"); exit 2 }

if (Test-Path $runFile) {
    Write-Host "Another request is already waiting in run.txt; this one will run after it."
}
$started = Get-Date
# The runner reads run.txt once a second; write the whole file at once.
[System.IO.File]::WriteAllText($runFile, $specs + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Requested: $specs"

$deadline = $started.AddSeconds($TimeoutSec)
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds $PollMs
    if (-not (Test-Path $resultFile)) { continue }
    if ((Get-Item $resultFile).LastWriteTime -lt $started.AddSeconds(-1)) { continue }
    $text = [System.IO.File]::ReadAllText($resultFile)
    $first = ($text -split "`n")[0].TrimEnd("`r")
    if (-not $first.EndsWith(" run: $specs")) { continue } # someone else's result
    if ($text -notmatch '(?m)^SUMMARY ') { continue }       # not finished writing
    Write-Output $text.TrimEnd()
    $m = [regex]::Match($text, '(?m)^SUMMARY pass=\d+ fail=(\d+) error=(\d+) timeout=(\d+) aborted=(\d+) skip=\d+ unknown=(\d+)')
    $bad = 0
    for ($i = 1; $i -le 5; $i++) { $bad += [int]$m.Groups[$i].Value }
    if ($bad -eq 0) { exit 0 } else { exit 1 }
}
[Console]::Error.WriteLine("No result within $TimeoutSec s. Is the server running with gmod-devtest-runner, and is DataDir correct?")
exit 2
