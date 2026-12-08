# Installs Mistria Access into the game folder.
#   - assets.zip is backed up once to assets.zip.fom-backup, then patched from that backup.
#   - SDL3.dll is renamed to SDL3_orig.dll and replaced by the speech proxy.
# Run again after a game update: it notices new game files and re-applies.
param(
    [string] $GameDir = "C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria"
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$build = Join-Path $root 'build'

if (Get-Process FieldsOfMistria -ErrorAction SilentlyContinue) { throw "Close Fields of Mistria first." }

function Test-IsProxy([string] $path) {
    if (-not (Test-Path $path)) { return $false }
    $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($path))
    return $text.Contains('FOM_ACCESS_PROXY_MARKER')
}

$zip = Join-Path $GameDir 'assets.zip'
$backup = Join-Path $GameDir 'assets.zip.fom-backup'
$sdl = Join-Path $GameDir 'SDL3.dll'
$sdlOrig = Join-Path $GameDir 'SDL3_orig.dll'

# 1. Original SDL3. If SDL3.dll isn't the proxy, it's the game's own (fresh install or a game update).
if (-not (Test-IsProxy $sdl)) {
    Copy-Item $sdl $sdlOrig -Force
    "Saved the game's SDL3.dll as SDL3_orig.dll"
}

# 2. Build against that SDL3.
& (Join-Path $root 'build.ps1') -GameDir $GameDir

# 3. assets.zip backup. A zip without the mod's folder is an original (fresh install or a game update).
& "$build\fompatch.exe" has $zip "assets/gml/scripts/Access/Access.gml"
if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 3) { throw "Could not read $zip" }
$zipHasMod = ($LASTEXITCODE -eq 0)
if (-not $zipHasMod) {
    "Backing up assets.zip (about 600 MB)..."
    Copy-Item $zip $backup -Force
} elseif (-not (Test-Path $backup)) {
    throw "assets.zip already has the mod but there is no backup. Verify the game files in Steam, then run this again."
}

# 4. Patch from the backup.
& "$build\fompatch.exe" patch $backup $zip (Join-Path $root 'mod')
if ($LASTEXITCODE -ne 0) { throw "Patching assets.zip failed; the game is unchanged." }

# 5. DLLs.
Copy-Item "$build\SDL3.dll" $sdl -Force
Copy-Item (Join-Path $root 'nvda\nvdaControllerClient.dll') $GameDir -Force
"Installed. Start the game from Steam as usual."
