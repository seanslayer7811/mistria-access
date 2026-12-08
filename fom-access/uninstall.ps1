# Puts the game back the way it was.
param(
    [string] $GameDir = "C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria"
)
$ErrorActionPreference = 'Stop'
if (Get-Process FieldsOfMistria -ErrorAction SilentlyContinue) { throw "Close Fields of Mistria first." }

$backup = Join-Path $GameDir 'assets.zip.fom-backup'
$sdlOrig = Join-Path $GameDir 'SDL3_orig.dll'
if (Test-Path $backup) { Move-Item $backup (Join-Path $GameDir 'assets.zip') -Force; "Restored assets.zip" }
if (Test-Path $sdlOrig) { Move-Item $sdlOrig (Join-Path $GameDir 'SDL3.dll') -Force; "Restored SDL3.dll" }
foreach ($f in 'nvdaControllerClient.dll', 'fom_access.log', 'mistria_access.log') {
    $p = Join-Path $GameDir $f
    if (Test-Path $p) { Remove-Item $p }
}
"Uninstalled."
