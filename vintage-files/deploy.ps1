param([switch]$Initialize, [string]$KeyFile = "$PSScriptRoot\..\..\resources-302.dpapi")
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
Add-Type -AssemblyName System.Security
if ($Initialize -and !(Test-Path -LiteralPath $KeyFile)) {
    $key = node -e "process.stdout.write(require('node:crypto').generateKeyPairSync('ed25519').privateKey.export({format:'der',type:'pkcs8'}).toString('base64'))"
    if ($LASTEXITCODE -or !$key) { throw 'Cannot generate key' }
    $blob = [Security.Cryptography.ProtectedData]::Protect([Convert]::FromBase64String($key),$null,'CurrentUser')
    [IO.File]::WriteAllBytes([IO.Path]::GetFullPath($KeyFile),$blob)
}
$encoded = [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes([IO.Path]::GetFullPath($KeyFile)),$null,'CurrentUser'))
$public = $encoded | node -e "const c=require('node:crypto'),k=c.createPrivateKey({key:Buffer.from(require('fs').readFileSync(0,'utf8').trim(),'base64'),format:'der',type:'pkcs8'});console.log(c.createPublicKey(k).export({type:'spki',format:'der'}).subarray(-32).toString('base64'))"
if ($LASTEXITCODE -or !$public) { throw 'Invalid key' }
if ($Initialize) { Write-Output $public; return }
if (!(Select-String -Quiet -LiteralPath ..\ThreeOneOSSix\ResourceSync.swift -SimpleMatch "static let pinnedKey = ""$public""")) {throw 'Wrong public key for this build'}
node test.mjs
if ($LASTEXITCODE) {throw 'Worker tests failed'}
$encoded | npx.cmd --yes wrangler@4.176.2 secret put RESOURCE_SIGNING_PKCS8 --name vintage-files
if ($LASTEXITCODE) {throw 'Unable to install resource signing key'}
npx.cmd --yes wrangler@4.176.2 deploy --keep-vars
if ($LASTEXITCODE) {throw 'Deployment failed'}
$r=Invoke-WebRequest 'https://vintage-files.vintage-lite-keys.workers.dev/api/app/manifest' -UseBasicParsing
if ($r.StatusCode -ne 204 -and !(($r.Content | ConvertFrom-Json).signature)) {throw 'Manifest not ready'}
Write-Output "Manifest endpoint OK ($($r.StatusCode))"
