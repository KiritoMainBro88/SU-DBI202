[CmdletBinding()]
param(
    [string]$Server = 'localhost',
    [switch]$ConfirmRebuild
)

$ErrorActionPreference = 'Stop'

if (-not $ConfirmRebuild) {
    throw 'Evidence capture rebuilds objects in CosplayRentalDB. Re-run with -ConfirmRebuild after checking the target server.'
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$sqlcmd = (Get-Command sqlcmd -ErrorAction Stop).Source
$baseScript = Join-Path $repoRoot 'database\CosplayRentalDB_Group3.sql'
$advancedScript = Join-Path $repoRoot 'database\CosplayRentalDB_SQL_Group3.sql'
$testScript = Join-Path $repoRoot 'tests\verify_database.sql'
$evidencePath = Join-Path $repoRoot 'evidence\TEST_RESULTS.txt'

$version = & $sqlcmd -S $Server -E -W -h -1 -Q "SET NOCOUNT ON; SELECT CONCAT(CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(30)), ' | ', CAST(SERVERPROPERTY('Edition') AS nvarchar(100)));"
if ($LASTEXITCODE -ne 0) { throw "Cannot connect to SQL Server '$Server'." }

& $sqlcmd -S $Server -E -b -i $baseScript | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Base database script failed.' }

& $sqlcmd -S $Server -E -b -i $advancedScript | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Advanced SQL script failed.' }

$testOutput = & $sqlcmd -S $Server -E -b -W -s '|' -w 240 -i $testScript 2>&1
$exitCode = $LASTEXITCODE

$lines = @(
    'DBI202 GROUP 3 - COSPLAY RENTAL DATABASE'
    'EXECUTABLE VERIFICATION EVIDENCE'
    "Captured: $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'))"
    "Target: $Server / CosplayRentalDB"
    "SQL Server: $(($version -join ' ').Trim())"
    'Command sequence:'
    '  1. sqlcmd -b -i database/CosplayRentalDB_Group3.sql'
    '  2. sqlcmd -b -i database/CosplayRentalDB_SQL_Group3.sql'
    '  3. sqlcmd -b -i tests/verify_database.sql'
    "Exit code: $exitCode"
    ''
    'TEST OUTPUT'
    '-----------'
)
$lines += $testOutput | ForEach-Object { $_.ToString().TrimEnd() } | Where-Object { $_ -ne '' }

[System.IO.File]::WriteAllLines($evidencePath, $lines, [System.Text.UTF8Encoding]::new($false))

if ($exitCode -ne 0) {
    throw "Regression verification failed. Evidence saved to $evidencePath"
}

Write-Host "Verification evidence saved to $evidencePath"
