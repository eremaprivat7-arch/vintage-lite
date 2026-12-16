[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$head = (& git -C $root rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Cannot read the preview checkout.' }
$changes = @(& git -C $root status --porcelain --untracked-files=all)
if ($LASTEXITCODE -ne 0 -or $changes.Count -ne 0) { throw 'Use the clean preview worktree; do not stage files from the working project.' }
$origin = (& git -C $root remote get-url origin).Trim()
if ($LASTEXITCODE -ne 0 -or $origin -notmatch 'github\.com[:/]eremaprivat7-arch/vintage-lite(?:\.git)?$') { throw 'Unexpected origin.' }
$branch = 'ci/vintage-winter-' + $head.Substring(0,12)
& git -C $root push origin "${head}:refs/heads/$branch"
if ($LASTEXITCODE -ne 0) { throw 'Push failed. Production was not changed.' }
Write-Host "Preview branch: $branch"
Write-Host 'Open GitHub Actions and download the VintageLite-IPA artifact after a successful build.'
Write-Host 'No release tag or main update was sent. Test the unsigned IPA with your existing signing method.'
