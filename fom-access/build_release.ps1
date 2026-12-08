# Builds the release: release\MistriaAccessSetup.exe (the whole mod in one program)
# and release\MistriaAccess-<version>.zip (the exe plus the README).
#
# Needs Visual Studio 2022 Build Tools (for the SDL3 proxy) and the game installed
# (the proxy forwards every export of the game's own SDL3.dll).
param(
    [string] $GameDir = "C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria",
    [string] $Version = "1.1"
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$build = Join-Path $root 'build'
$release = Join-Path $root 'release'

# 1. The DLL and the command-line patcher.
& (Join-Path $root 'build.ps1') -GameDir $GameDir

# 2. The payload: everything the setup program drops into the game folder.
$payload = Join-Path $build 'payload'
if (Test-Path $payload) { Remove-Item $payload -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $payload 'mod') | Out-Null
Copy-Item (Join-Path $root 'mod\edits.txt') (Join-Path $payload 'mod') -Force
Copy-Item (Join-Path $root 'mod\add') (Join-Path $payload 'mod\add') -Recurse -Force
Copy-Item (Join-Path $build 'SDL3.dll') $payload -Force
Copy-Item (Join-Path $root 'nvda\nvdaControllerClient.dll') $payload -Force
$payloadZip = Join-Path $build 'payload.zip'
if (Test-Path $payloadZip) { Remove-Item $payloadZip -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($payload, $payloadZip)
"Payload: $((Get-Item $payloadZip).Length) bytes"

# 3. The setup program, with the payload embedded.
New-Item -ItemType Directory -Force $release | Out-Null
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$exe = Join-Path $release 'MistriaAccessSetup.exe'
& $csc /nologo /optimize+ /target:winexe /main:MistriaAccessSetup /out:"$exe" `
    /resource:"$payloadZip,payload.zip" `
    /r:"$fw\System.Windows.Forms.dll" /r:"$fw\System.Drawing.dll" `
    /r:"$fw\System.IO.Compression.dll" /r:"$fw\System.IO.Compression.FileSystem.dll" `
    "$root\tools\MistriaAccessSetup.cs" "$root\tools\fompatch.cs"
if ($LASTEXITCODE -ne 0) { throw "setup build failed" }
"Built $exe"

# 4. The release zip.
Copy-Item (Join-Path $root 'README.md') $release -Force
$zip = Join-Path $release "MistriaAccess-$Version.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
$stage = Join-Path $build 'release-stage'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item $exe $stage; Copy-Item (Join-Path $root 'README.md') $stage
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip)
"Release: $zip"
