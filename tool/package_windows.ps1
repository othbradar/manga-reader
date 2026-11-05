param([string]$Flutter = 'flutter', [string]$Architecture = 'x64')
$ErrorActionPreference = 'Stop'
function Invoke-Flutter {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Arguments)
    $previous = $ErrorActionPreference
    try {
        # Windows PowerShell 5 wraps native stderr (including normal warnings)
        # as ErrorRecords when redirected. Only the process exit code is decisive.
        $ErrorActionPreference = 'Continue'
        & $Flutter @Arguments
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    if ($code -ne 0) { throw "Flutter failed ($code): $Arguments" }
}
if ($Architecture -ne 'x64') { throw 'This release targets Windows 10/11 x64.' }
$project = Split-Path $PSScriptRoot -Parent
Push-Location $project
try {
    Invoke-Flutter pub get --enforce-lockfile
    Invoke-Flutter analyze
    # Flutter 3.44 selects Windows architecture from the running Dart SDK.
    # Use the x64 Flutter/Dart SDK, including on Windows 11 ARM.
    Invoke-Flutter build windows --release
    $bundle = Join-Path $project 'build\windows\x64\runner\Release'
    foreach ($file in @('copymanga_reader.exe', 'flutter_windows.dll', 'reader_jxl.dll', 'sqlite3.dll', 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'data\app.so')) {
        if (!(Test-Path (Join-Path $bundle $file))) { throw "Missing runtime file: $file" }
    }
    # Run native decoder + SQLite + reader/controller tests on Windows before packaging.
    $previousCodec = $env:COPYMANGA_JXL_LIBRARY
    try {
        $env:COPYMANGA_JXL_LIBRARY = Join-Path $bundle 'reader_jxl.dll'
        Invoke-Flutter test --reporter expanded
    } finally { $env:COPYMANGA_JXL_LIBRARY = $previousCodec }
    $version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*(.+)$').Matches.Groups[1].Value)
    $out = Join-Path $project 'build\releases'
    New-Item -ItemType Directory -Force $out | Out-Null
    $zip = Join-Path $out "CopyMangaReader-$version-windows-x64.zip"
    if (Test-Path $zip) { throw "Package already exists: $zip" }
    # Compress-Archive opens input files exclusively. Snapshot the runtime first
    # so an already running smoke-test EXE cannot lock the archive operation.
    $stage = Join-Path $out ('.windows-stage-' + [Guid]::NewGuid().ToString('N'))
    $partial = Join-Path $out ('.windows-package-' + [Guid]::NewGuid().ToString('N') + '.zip')
    try {
        New-Item -ItemType Directory $stage | Out-Null
        Copy-Item -Path "$bundle\*" -Destination $stage -Recurse
        # Omit a stale tester-only manifest from older incremental builds.
        $testManifest = Join-Path $stage 'native_assets.json'
        if (Test-Path -LiteralPath $testManifest) { Remove-Item -LiteralPath $testManifest }
        Compress-Archive -Path "$stage\*" -DestinationPath $partial -CompressionLevel Optimal
        Move-Item -LiteralPath $partial -Destination $zip
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    }
    $hash = Get-FileHash $zip -Algorithm SHA256
    [IO.File]::WriteAllText("$zip.sha256",
        "$($hash.Hash.ToLower())  $([IO.Path]::GetFileName($zip))`n", [Text.Encoding]::ASCII)
    Write-Output $zip
} finally { Pop-Location }
