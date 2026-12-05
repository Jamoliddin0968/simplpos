#requires -Version 5.1
param(
    [string]$Flutter = 'flutter.bat',
    [Parameter(Mandatory = $true)]
    [string]$VcRedist,
    [string]$InnoCompiler = (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    [uri]$UpdateFeed,
    [string]$SigningThumbprint,
    [string]$SignTool = 'signtool.exe',
    [string]$Output = (Join-Path $PSScriptRoot '..\out')
)
$ErrorActionPreference = 'Stop'

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed ($LASTEXITCODE)." }
}

$redist = (Resolve-Path -LiteralPath $VcRedist).Path
$signature = Get-AuthenticodeSignature -LiteralPath $redist
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Microsoft Corporation,') {
    throw 'Provide the Microsoft-signed x64 Visual C++ Redistributable.'
}

if ([bool]$UpdateFeed -ne [bool]$SigningThumbprint) {
    throw 'Provide both -UpdateFeed and -SigningThumbprint for an update-enabled release.'
}
if ($UpdateFeed) {
    if (!$UpdateFeed.IsAbsoluteUri -or $UpdateFeed.Scheme -ne 'https' -or
        $UpdateFeed.UserInfo -or $UpdateFeed.Query -or $UpdateFeed.Fragment -or
        !$UpdateFeed.AbsolutePath.EndsWith('/windows-x64.json')) {
        throw 'The update feed must be an HTTPS URL ending in /windows-x64.json.'
    }
    if ($SigningThumbprint -notmatch '^[A-Fa-f0-9]{40}$') {
        throw 'Provide a 40-character Windows certificate thumbprint.'
    }
    $certificate = Get-Item -LiteralPath "Cert:\CurrentUser\My\$SigningThumbprint"
    if (!$certificate.HasPrivateKey) { throw 'The signing certificate has no private key.' }
    $hasher = [Security.Cryptography.SHA256]::Create()
    try {
        $publisher = [BitConverter]::ToString($hasher.ComputeHash($certificate.RawData)).Replace('-', '').ToLowerInvariant()
    } finally {
        $hasher.Dispose()
    }
}

$project = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\desktop_pos')).Path
$installer = Join-Path $PSScriptRoot 'SimplPOS.iss'
$outputDir = (New-Item -ItemType Directory -Path $Output -Force).FullName

Push-Location $project
try {
    $versionLine = Select-String -Path 'pubspec.yaml' -Pattern '^version:\s*((?:0|[1-9][0-9]{0,4})(?:\.(?:0|[1-9][0-9]{0,4})){2})(?:\+[0-9]+)?\s*$'
    if (!$versionLine) { throw 'Could not read the version in pubspec.yaml.' }
    $version = $versionLine.Matches[0].Groups[1].Value
    if ($version.Split('.') | Where-Object { [int]$_ -gt 65535 }) {
        throw 'Windows version components must be between 0 and 65535.'
    }
    Invoke-Checked $Flutter @('pub', 'get', '--enforce-lockfile')
    $buildArgs = @('build', 'windows', '--release', '--no-pub',
        '--dart-define=SIMPLPOS_API_URL=https://pos-api.simpl.uz/api/v1/')
    if ($UpdateFeed) {
        $buildArgs += @("--dart-define=SIMPLPOS_VERSION=$version",
            "--dart-define=SIMPLPOS_UPDATE_FEED=$($UpdateFeed.AbsoluteUri)",
            "--dart-define=SIMPLPOS_UPDATE_PUBLISHER=$publisher")
    }
    Invoke-Checked $Flutter $buildArgs
    $payload = (Resolve-Path 'build\windows\x64\runner\Release').Path
    foreach ($file in 'simplpos_cashier.exe', 'flutter_windows.dll', 'printing_plugin.dll', 'pdfium.dll',
        'data\app.so', 'data\icudtl.dat', 'data\flutter_assets\AssetManifest.bin') {
        if (!(Test-Path (Join-Path $payload $file) -PathType Leaf)) {
            throw "Flutter release is missing $file. Run flutter clean and rebuild."
        }
    }
    Invoke-Checked $InnoCompiler @("/DPayload=$payload", "/DVcRedist=$redist",
        "/DAppVersion=$version", "/O$outputDir", $installer)

    if ($UpdateFeed) {
        $name = "SimplPOS-Kassa-API-$version-Setup-x64.exe"
        $package = Join-Path $outputDir $name
        Invoke-Checked $SignTool @('sign', '/sha1', $SigningThumbprint, '/fd', 'SHA256',
            '/tr', 'http://timestamp.digicert.com', '/td', 'SHA256', $package)
        $signed = Get-AuthenticodeSignature -LiteralPath $package
        if ($signed.Status -ne 'Valid' -or $signed.SignerCertificate.Thumbprint -ne $SigningThumbprint) {
            throw 'Installer signature verification failed.'
        }

        [ordered]@{
            version = $version
            installer = $name
            sha256 = (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash.ToLowerInvariant()
        } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $outputDir 'windows-x64.json') -Encoding Ascii
    }
} finally {
    Pop-Location
}
