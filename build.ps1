# Builds build\SDL3.dll (speech proxy) and build\fompatch.exe (assets.zip patcher).
param(
    [string] $GameDir = "C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria"
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$build = Join-Path $root 'build'
New-Item -ItemType Directory -Force $build | Out-Null

$vs = "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools"
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
if (-not (Test-Path $vcvars)) { throw "Visual Studio 2022 Build Tools not found at $vs" }
$dumpbin = Get-ChildItem (Join-Path $vs 'VC\Tools\MSVC') -Recurse -Filter dumpbin.exe |
    Where-Object FullName -match 'Hostx64\\x64' | Select-Object -First 1 -ExpandProperty FullName

# The real SDL3: SDL3_orig.dll once the mod is installed, SDL3.dll before.
$realSdl = Join-Path $GameDir 'SDL3_orig.dll'
if (-not (Test-Path $realSdl)) { $realSdl = Join-Path $GameDir 'SDL3.dll' }
& (Join-Path $root 'tools\gen_def.ps1') -SdlDll $realSdl -OutHeader (Join-Path $build 'sdl3_forwards.h') -Dumpbin $dumpbin

$cl = "cl /nologo /std:c++17 /EHsc /O2 /MT /W3 /DUNICODE /D_UNICODE /D_CRT_SECURE_NO_WARNINGS /LD " +
      "/I`"$build`" `"$root\src\sdl3proxy.cpp`" " +
      "/Fo`"$build\sdl3proxy.obj`" /Fe`"$build\SDL3.dll`" " +
      "/link /IMPLIB:`"$build\SDL3_proxy.lib`" ole32.lib user32.lib"
# vcvars looks for vswhere.exe on the PATH; the installer folder isn't always there.
$installer = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
if ((Test-Path $installer) -and ($env:PATH -notlike "*$installer*")) { $env:PATH = "$installer;$env:PATH" }
cmd /c "call `"$vcvars`" >nul && $cl > `"$build\compile.log`" 2>&1"
if ($LASTEXITCODE -ne 0) { Get-Content "$build\compile.log"; throw "SDL3 proxy build failed" }
"Built $build\SDL3.dll"

$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
& $csc /nologo /optimize+ /out:"$build\fompatch.exe" `
    /r:"$fw\System.IO.Compression.dll" /r:"$fw\System.IO.Compression.FileSystem.dll" `
    "$root\tools\fompatch.cs"
if ($LASTEXITCODE -ne 0) { throw "fompatch build failed" }
"Built $build\fompatch.exe"
