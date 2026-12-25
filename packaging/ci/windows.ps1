# Run in the x64 MSVC environment, after windows-backend.ps1.
$ErrorActionPreference = 'Stop'
$root = $pwd.Path
$env:MOONLIGHT7_UPDATE_REPO = 'Nonary/Tsuki'
$sdl = 'SDL3-devel-3.4.22-VC.zip'
Invoke-WebRequest "https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/$sdl" -OutFile "build/$sdl" -UseBasicParsing
if ((Get-FileHash "build/$sdl").Hash -ne '8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b') {
    throw 'Unexpected SDL3 archive'
}
Expand-Archive "build/$sdl" -DestinationPath build
$env:SDL3_DIR = "$root\build\SDL3-3.4.22"
cmake -S deps/mdns -B build/mdns -G Ninja -DBUILD_SHARED_LIBS=OFF -DCMAKE_BUILD_TYPE=Release "-DCMAKE_INSTALL_PREFIX=$root/build/prefix"
if ($LASTEXITCODE) { throw 'mDNS configuration failed' }
cmake --build build/mdns --parallel 4
if ($LASTEXITCODE) { throw 'mDNS compilation failed' }
cmake --install build/mdns
if ($LASTEXITCODE) { throw 'mDNS install failed' }
function Build-QtProject($Dir, $Project) {
    New-Item -ItemType Directory $Dir | Out-Null
    Push-Location $Dir
    try {
        qmake "$root\$Project" "MDNS_PREFIX=$($root.Replace('\','/'))/build/prefix" "VERSION=$env:VERSION"
        if ($LASTEXITCODE) { throw "qmake failed for $Project" }
        nmake /nologo
        if ($LASTEXITCODE) { throw "nmake failed for $Project" }
    } finally { Pop-Location }
}
Build-QtProject build/pyro packaging/ci/pyro.pro
Build-QtProject ui/windows/out ui/windows/ui.pro
$runtime = "$root\build\runtime"
$ui = New-Item -ItemType Directory "$runtime\UI"
Copy-Item build/pyro/moonlight7-pyro.dll $runtime
Copy-Item "$env:SDL3_DIR\lib\x64\SDL3.dll" $ui.FullName
Copy-Item "$env:SDL3_DIR\LICENSE.txt" "$ui\LICENSE"
Copy-Item ui/windows/assets/Inter-OFL.txt $ui.FullName
Copy-Item ui/windows/out/release/Moonlight7.exe $ui.FullName
windeployqt --release --no-compiler-runtime --no-translations --no-opengl-sw --qmldir ui/windows --include-plugins qoffscreen "$ui\Moonlight7.exe"
if ($LASTEXITCODE) { throw 'Qt deployment failed' }

# The stage helper checks the ABI, fixture and offscreen Qt with a system-only PATH.
# Use a child process so its test environment cannot affect WiX or archive creation.
powershell -NoProfile -File ui/windows/install-rebuild.ps1 -RuntimePackage $runtime -StageOnly -StageOutput TsukiStage
if ($LASTEXITCODE) { throw 'Clean Windows staging failed' }
python packaging/ci/notices.py TsukiStage/LICENSES
if ($LASTEXITCODE) { throw 'Could not stage licenses' }
$tools = New-Item -ItemType Directory build/tools
foreach ($name in 'wixtoolset.sdk','wixtoolset.firewall.wixext') {
    $file = "$name.5.0.2.nupkg"
    Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/$name/5.0.2/$file" -OutFile "$tools\$file" -UseBasicParsing
}
# build.ps1 checks both NuGet SHA-256 values before extraction.
$compiler = "$env:VSINSTALLDIR\MSBuild\Current\Bin\Roslyn\csc.exe"
# Use the app-local runtime for the active MSVC toolset (VC143 or newer).
$crtDirs = @(Get-ChildItem -LiteralPath "$env:VCToolsRedistDir\x64" -Directory |
    Where-Object { $_.Name -match '^Microsoft\.VC[0-9]+\.CRT$' })
if ($crtDirs.Count -ne 1) { throw "Expected one x64 CRT in $env:VCToolsRedistDir" }
$crt = $crtDirs[0].FullName
Write-Host "Bundling $crt"
$out = "$root\build\setup"
$setup = "$root\packaging\windows\setup"
& "$setup\build.ps1" -Stage TsukiStage -Output $out -Compiler $compiler -Tools $tools.FullName -Crt $crt
& "$setup\tests\Inspect.ps1" -Output $out
& "$setup\tests\Smoke.ps1" -Output $out -Compiler $compiler -ScenariosOnly
& "$setup\tests\Runtime.ps1" -Output $out

# Zip the exact checked MSI payload, adding portable mode only to the ZIP.
New-Item -ItemType Directory dist | Out-Null
Copy-Item "$out\TsukiSetup.exe" "dist/Tsuki-Windows-x64-$env:VERSION-setup.exe"
Copy-Item "$out\payload" build/Tsuki -Recurse
New-Item -ItemType File build/Tsuki/portable.dat | Out-Null
$zip = "$root\dist\Tsuki-Windows-x64-$env:VERSION-portable.zip"
7z a -tzip $zip "$root\build\Tsuki"
if ($LASTEXITCODE) { throw 'Portable ZIP creation failed' }
7z t $zip
if ($LASTEXITCODE) { throw 'Portable ZIP integrity check failed' }
