[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
$outputPath = Join-Path $repoRoot 'evidence\SHA256SUMS.txt'

$files = Get-ChildItem -LiteralPath $repoRoot -Recurse -File | Where-Object {
    $_.FullName -ne $outputPath -and
    $_.FullName -notlike "$repoRoot\.git\*" -and
    $_.FullName -notlike "$repoRoot\tmp\*" -and
    $_.FullName -notlike '*\__pycache__\*' -and
    $_.Extension -notin @('.pyc', '.pyo')
}

$lines = foreach ($file in ($files | Sort-Object FullName)) {
    if (-not $file.FullName.StartsWith($repoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to hash a file outside the repository: $($file.FullName)"
    }
    $relative = $file.FullName.Substring($repoRoot.Length).TrimStart('\').Replace('\', '/')
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $relative"
}

[System.IO.File]::WriteAllLines($outputPath, $lines, [System.Text.UTF8Encoding]::new($false))
Write-Host "Wrote $($lines.Count) SHA-256 entries to $outputPath"
