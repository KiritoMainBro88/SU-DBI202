[CmdletBinding()]
param(
    [string]$Server = 'localhost',
    [switch]$ConfirmRebuild
)

$ErrorActionPreference = 'Stop'

if (-not $ConfirmRebuild) {
    throw 'This verification rebuilds objects in CosplayRentalDB. Re-run with -ConfirmRebuild after checking the target server.'
}

$sqlcmd = Get-Command sqlcmd -ErrorAction Stop
$repoRoot = Split-Path -Parent $PSScriptRoot
$baseScript = Join-Path $repoRoot 'database\CosplayRentalDB_Group3.sql'
$advancedScript = Join-Path $repoRoot 'database\CosplayRentalDB_SQL_Group3.sql'
$testScript = Join-Path $repoRoot 'tests\verify_database.sql'

foreach ($path in @($baseScript, $advancedScript, $testScript)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required file not found: $path"
    }
}

$serverName = & $sqlcmd.Source -S $Server -E -h -1 -W -Q "SET NOCOUNT ON; SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(128));"
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace(($serverName -join ''))) {
    throw "Cannot connect to SQL Server '$Server' with Windows authentication."
}

Write-Host "Verified target server: $($serverName.Trim())"
Write-Host 'Rebuilding the project database: CosplayRentalDB'

& $sqlcmd.Source -S $Server -E -b -i $baseScript
if ($LASTEXITCODE -ne 0) { throw 'Base database script failed.' }

& $sqlcmd.Source -S $Server -E -b -i $advancedScript
if ($LASTEXITCODE -ne 0) { throw 'Advanced SQL script failed.' }

& $sqlcmd.Source -S $Server -E -b -i $testScript
if ($LASTEXITCODE -ne 0) { throw 'Regression verification failed.' }

Write-Host 'Verification completed successfully.'
