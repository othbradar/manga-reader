param(
    [string]$Flutter = 'flutter',
    [string]$Architecture = 'x64',
    [switch]$Offline,
    [switch]$UseJunctions,
    [string]$AtlRoot
)
$ErrorActionPreference = 'Stop'
function Invoke-Flutter {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Arguments)
    $previous = $ErrorActionPreference
    try {
        # Windows PowerShell 5 wraps native stderr (including normal warnings)
        # as ErrorRecords when redirected. Only the process exit code is decisive.
        $ErrorActionPreference = 'Continue'
        $symlinkError = $false
        & $Flutter @Arguments 2>&1 | ForEach-Object {
            if ("$_" -match 'Building with plugins requires symlink support') { $symlinkError = $true }
            "$_"
        }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    # On a clean checkout Flutter writes the two plugin manifests *before*
    # trying symlinks. Only this specific failure of pub get can be retried.
    if ($code -ne 0 -and $symlinkError -and $UseJunctions -and $Arguments[0] -eq 'pub') {
        throw 'FlutterPluginSymlinksUnavailable'
    }
    if ($code -ne 0) { throw "Flutter failed ($code): $Arguments" }
}

function Assert-PlainDirectory([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    while ($null -ne $item) {
        if ($item -isnot [IO.DirectoryInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a directory without redirection: $($item.FullName)"
        }
        $item = $item.Parent
    }
}

function Assert-NoLinks([string]$Directory) {
    foreach ($item in Get-ChildItem -LiteralPath $Directory -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected link in release: $($item.FullName)"
        }
        if ($item.PSIsContainer) { Assert-NoLinks $item.FullName }
    }
}

function Initialize-PluginJunctions {
    # Only reference dependencies resolved by pub in its local hosted cache.
    # Never remove, replace or recursively copy a link or its destination.
    $config = Get-Content -Raw -Encoding UTF8 -LiteralPath '.dart_tool\package_config.json' | ConvertFrom-Json
    $plugins = Get-Content -Raw -Encoding UTF8 -LiteralPath '.flutter-plugins-dependencies' | ConvertFrom-Json
    $hosted = Join-Path ([Uri]$config.pubCache).LocalPath 'hosted'
    Assert-PlainDirectory $hosted
    foreach ($plugin in $plugins.plugins.windows) {
        $name = $plugin.name
        if ($name -notmatch '^[a-z][a-z0-9_]*$') { throw "Invalid plugin name: $name" }
        $package = $config.packages | Where-Object name -eq $name
        $target = Get-Item -LiteralPath ([Uri]$package.rootUri).LocalPath
        if ($target.Parent.Parent.FullName -ne $hosted -or $target.Name -notlike "$name-*" -or
            $target.FullName -ne ([IO.Path]::GetFullPath($plugin.path)).TrimEnd('\')) {
            throw "Unexpected plugin location: $name"
        }
        Assert-PlainDirectory $target.FullName
        $link = Join-Path $pluginDir $name
        if (!(Test-Path -LiteralPath $link)) {
            New-Item -ItemType Junction -Path $link -Target $target.FullName | Out-Null
        }
        $entry = Get-Item -LiteralPath $link -Force
        if ($entry.LinkType -notin 'Junction','SymbolicLink' -or
            ([string]$entry.Target).TrimEnd('\') -ne $target.FullName) {
            throw "Unexpected existing plugin entry: $link"
        }
    }
}

if ($Architecture -ne 'x64') { throw 'This release targets Windows 10/11 x64.' }
$project = Split-Path $PSScriptRoot -Parent
$previousAtl = $env:READER_ATL_ROOT
if ($AtlRoot) {
    $AtlRoot = (Get-Item -LiteralPath $AtlRoot).FullName
    foreach ($file in 'include\atlstr.h','lib\x64\atls.lib') {
        if (!(Test-Path -LiteralPath (Join-Path $AtlRoot $file) -PathType Leaf)) { throw "Missing ATL file: $file" }
    }
}
Push-Location $project
try {
    if ($AtlRoot) { $env:READER_ATL_ROOT = $AtlRoot }
    if ($UseJunctions) {
        $pluginDir = Join-Path $project 'windows\flutter'
        Assert-PlainDirectory $pluginDir
        foreach ($child in 'ephemeral','.plugin_symlinks') {
            $pluginDir = Join-Path $pluginDir $child
            if (!(Test-Path -LiteralPath $pluginDir)) { New-Item -ItemType Directory -Path $pluginDir | Out-Null }
            Assert-PlainDirectory $pluginDir
        }
        foreach ($entry in Get-ChildItem -LiteralPath $pluginDir -Force) {
            if ($entry.LinkType -notin 'Junction','SymbolicLink') { throw "Unexpected plugin entry: $entry" }
        }
    }
    $pubArgs = @('pub', 'get', '--enforce-lockfile')
    if ($Offline) { $pubArgs += '--offline' }
    try { Invoke-Flutter @pubArgs } catch {
        if ($_.Exception.Message -ne 'FlutterPluginSymlinksUnavailable') { throw }
        Initialize-PluginJunctions
        Invoke-Flutter @pubArgs
    }
    if ($UseJunctions) { Initialize-PluginJunctions }
    Invoke-Flutter analyze --no-pub
    # Flutter 3.44 selects Windows architecture from the running Dart SDK.
    # Use the x64 Flutter/Dart SDK, including on Windows 11 ARM.
    Invoke-Flutter build windows --release --no-pub
    $bundle = Join-Path $project 'build\windows\x64\runner\Release'
    foreach ($file in @('copymanga_reader.exe', 'flutter_windows.dll', 'reader_jxl.dll', 'sqlite3.dll', 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'data\app.so', 'file_selector_windows_plugin.dll', 'flutter_secure_storage_windows_plugin.dll')) {
        if (!(Test-Path (Join-Path $bundle $file))) { throw "Missing runtime file: $file" }
    }
    # Run native decoder + SQLite + reader/controller tests on Windows before packaging.
    $previousCodec = $env:COPYMANGA_JXL_LIBRARY
    try {
        $env:COPYMANGA_JXL_LIBRARY = Join-Path $bundle 'reader_jxl.dll'
        Invoke-Flutter test --no-pub --reporter expanded
    } finally { $env:COPYMANGA_JXL_LIBRARY = $previousCodec }
    $version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*(.+)$').Matches.Groups[1].Value)
    if ($version -notmatch '^\d+\.\d+\.\d+[-+.a-zA-Z0-9]*$') { throw "Invalid version: $version" }
    $out = Join-Path $project 'build\releases'
    New-Item -ItemType Directory -Force $out | Out-Null
    Assert-PlainDirectory $out
    Assert-PlainDirectory $bundle
    Assert-NoLinks $bundle
    $zip = Join-Path $out "CopyMangaReader-$version-windows-x64.zip"
    if ((Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath "$zip.sha256")) {
        throw "Package or checksum already exists: $zip"
    }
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
        if (Test-Path -LiteralPath $stage) {
            Assert-PlainDirectory $stage
            if ((Split-Path $stage -Parent) -ne $out) { throw "Unexpected stage path: $stage" }
            Assert-NoLinks $stage
            Remove-Item -LiteralPath $stage -Recurse -Force
        }
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    }
    $hash = Get-FileHash $zip -Algorithm SHA256
    [IO.File]::WriteAllText("$zip.sha256",
        "$($hash.Hash.ToLower())  $([IO.Path]::GetFileName($zip))`n", [Text.Encoding]::ASCII)
    Write-Output $zip
} finally {
    $env:READER_ATL_ROOT = $previousAtl
    Pop-Location
}
