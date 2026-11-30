#requires -Version 7.4
param([switch]$Apply, [switch]$BuildOutputs)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Split-Path $PSScriptRoot -Parent)).TrimEnd('\')
if (!(Test-Path -LiteralPath (Join-Path $root '.git'))) { throw 'Run from the active repository.' }
# Explicit generated/obsolete evidence only. Source, credentials and SDK/AVD are excluded.
$names = @('qa-current-login.png', 'qa-current-login2.png', 'qa-current-start.png',
    'qa-current-start.xml', 'qa-home.png', 'qa-home2.png', 'qa-profile.png',
    'qa-profile2.png', 'qa-window.xml')
if ($BuildOutputs) { $names += @('build', 'app/build') }
# The running shared emulator owns its redirected log files. Preserve those
# handles while replacing all other QA evidence; never stop the device to clean.
$current = Join-Path $root 'qa/current'
if (Test-Path -LiteralPath $current) {
    $names += @(Get-ChildItem -LiteralPath $current -Force |
        Where-Object { $_.Name -notin @('emulator.log', 'emulator-error.log') } |
        ForEach-Object { 'qa/current/' + $_.Name })
}
$targets = foreach ($name in $names) {
    $path = [IO.Path]::GetFullPath((Join-Path $root $name))
    if (!$path.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "Outside repository: $path" }
    if (!(Test-Path -LiteralPath $path)) { continue }
    $tracked = git -C $root ls-files -- $name
    if ($LASTEXITCODE -ne 0 -or $tracked) { throw "Tracked files refused: $name" }
    $item = Get-Item -LiteralPath $path -Force
    # Reject reparse points in ancestors and descendants before any mutation.
    $cursor = $item
    while ($cursor -and $cursor.FullName -ne $root) {
        if ($cursor.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Link refused: $($cursor.FullName)" }
        $cursor = if ($cursor.PSIsContainer) { $cursor.Parent } else { $cursor.Directory }
    }
    $children = if ($item.PSIsContainer) { @(Get-ChildItem -LiteralPath $path -Force -Recurse) } else { @($item) }
    if ($children | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) { throw "Nested link refused: $path" }
    [pscustomobject]@{RelativePath=$name; Path=$path; Bytes=($children | Where-Object { !$_.PSIsContainer } | Measure-Object Length -Sum).Sum}
}
$targets | Select-Object RelativePath, Bytes | Format-Table
if (!$Apply) { Write-Host 'Preview only. Add -Apply after reviewing this allowlist.'; return }
foreach ($target in $targets) { Remove-Item -LiteralPath $target.Path -Recurse -Force }
$evidence = Join-Path $root 'qa/current'
New-Item -ItemType Directory -Path $evidence -Force | Out-Null
$targets | Select-Object RelativePath, Bytes | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $evidence 'cleanup.json') -Encoding utf8
