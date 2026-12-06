param(
    [string]$SourcePath = "",
    [string]$SourceCommit = "2643c8f224520c4b1c7bd0864dbb06a5da283450"
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$SourceRepo = 'https://github.com/Manan2004/PvZ2-Gardendless-iOS.git'
$TempRepo = Join-Path $ProjectRoot '.game-source-temp'

if ([string]::IsNullOrWhiteSpace($SourcePath)) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is required to download the 0.16.31 game files.'
    }

    if (Test-Path $TempRepo) {
        Remove-Item -Recurse -Force $TempRepo
    }

    git clone --depth 1 --filter=blob:none --sparse $SourceRepo $TempRepo
    if ($LASTEXITCODE -ne 0) { throw 'Could not clone the game asset repository.' }

    git -C $TempRepo fetch --depth 1 origin $SourceCommit
    if ($LASTEXITCODE -ne 0) { throw 'Could not fetch the pinned 0.16.31 asset snapshot.' }

    git -C $TempRepo sparse-checkout set www
    if ($LASTEXITCODE -ne 0) { throw 'Could not enable sparse checkout for www.' }

    git -C $TempRepo checkout $SourceCommit
    if ($LASTEXITCODE -ne 0) { throw 'Could not check out the pinned 0.16.31 asset snapshot.' }

    $SourcePath = $TempRepo
}

$SourceWww = Join-Path (Resolve-Path $SourcePath) 'www'
$IndexHtml = Join-Path $SourceWww 'index.html'
if (-not (Test-Path $IndexHtml)) {
    throw "The source folder does not contain www/index.html: $SourcePath"
}

$IndexText = Get-Content -Raw -Path $IndexHtml
if ($IndexText -notmatch 'PvZ2 Gardendless Online \| 0\.16\.31') {
    throw 'The downloaded game files are not version 0.16.31. Refusing to package a different version.'
}

$DestinationWww = Join-Path $ProjectRoot 'www'
if (Test-Path $DestinationWww) {
    Remove-Item -Recurse -Force $DestinationWww
}
Copy-Item -Recurse -Force $SourceWww $DestinationWww

# The desktop wrapper uses a local loopback HTTP server, so relative game
# assets and SystemJS module requests stay on one stable origin.
# Update the iOS shim's stale version text to match the pinned game snapshot.
$PatchPath = Join-Path $DestinationWww 'tmpPatch.js'
if (Test-Path $PatchPath) {
    $PatchText = Get-Content -Raw -Path $PatchPath
    $PatchText = $PatchText.Replace('v0.16.26', 'v0.16.31').Replace('0.16.26', '0.16.31')

    # The upstream iOS compatibility shim redirects this native Markdown window
    # to the iOS-port GitHub README. That is not a game page and should not open
    # a browser tab on Windows desktop. Disable only this optional helper.
    $IosReadmeRedirect = "openMarkdownWindow: (filePath, title, tag) => window.open('https://github.com/Manan2004/PvZ2-Gardendless-iOS#readme', '_blank'),"
    $DesktopNoop = "openMarkdownWindow: (filePath, title, tag) => { console.info('[Desktop] Markdown helper disabled:', title || filePath || ''); return null; },"
    $PatchText = $PatchText.Replace($IosReadmeRedirect, $DesktopNoop)

    Set-Content -Path $PatchPath -Value $PatchText -Encoding UTF8
}

Write-Host 'Game files for PvZ2 Gardendless 0.16.31 are ready in ./www'
