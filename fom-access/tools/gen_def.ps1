# Writes build\sdl3_forwards.h: every export of the game's real SDL3 forwarded to
# SDL3_orig.dll, except SDL_SetClipboardText, which the proxy implements.
param(
    [Parameter(Mandatory)] [string] $SdlDll,
    [Parameter(Mandatory)] [string] $OutHeader,
    [Parameter(Mandatory)] [string] $Dumpbin
)
$ErrorActionPreference = 'Stop'

$lines = & $Dumpbin /nologo /exports $SdlDll
$names = foreach ($l in $lines) {
    # "    ordinal hint RVA      name"
    if ($l -match '^\s+\d+\s+[0-9A-F]+\s+[0-9A-F]{8}\s+(\S+)') { $Matches[1] }
}
if ($names.Count -lt 100) { throw "Only found $($names.Count) exports in $SdlDll; is that the real SDL3?" }
if ($names -contains 'FomAccessProxyMarker') { throw "$SdlDll is the mod's proxy, not the real SDL3." }
if ($names -notcontains 'SDL_SetClipboardText') { throw "SDL_SetClipboardText missing from $SdlDll" }

$out = New-Object System.Collections.Generic.List[string]
$out.Add("// Generated from $SdlDll by tools\gen_def.ps1. Do not edit.")
foreach ($n in $names) {
    if ($n -eq 'SDL_SetClipboardText') {
        $out.Add('#pragma comment(linker, "/export:SDL_SetClipboardText=Proxy_SDL_SetClipboardText")')
    } else {
        $out.Add("#pragma comment(linker, `"/export:$n=SDL3_orig.$n`")")
    }
}
$out.Add('#pragma comment(linker, "/export:FomAccessProxyMarker,DATA")')
[IO.File]::WriteAllLines($OutHeader, $out)
"Wrote $OutHeader with $($names.Count) exports"
