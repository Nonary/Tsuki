# Use the GNU Rust host so Cargo's native builds have the same target and host.
param([Parameter(Mandatory)][string]$Msys)
$ErrorActionPreference = 'Stop'
$env:PATH = "$Msys\ucrt64\bin;$env:PATH"
$env:MOONLIGHT_COMMON_CHECKOUT = "$pwd\deps\common"
$env:CMAKE_GENERATOR = 'Ninja'
$env:CC = 'gcc'
$env:CXX = 'g++'
$env:PKG_CONFIG = 'pkgconf'
$env:OPENSSL_DIR = "$Msys\ucrt64"
$toolchain = 'stable-x86_64-pc-windows-gnu'
rustup toolchain install $toolchain --profile minimal
if ($LASTEXITCODE) { throw 'GNU Rust installation failed' }
cargo "+$toolchain" build --locked --release --bin moonlight-7 --target-dir backend-target
if ($LASTEXITCODE) { throw 'Backend build failed' }
foreach ($plugin in 'core-vrr','core-repair') {
    cmake -S "sdk/modules/client/$plugin" -B "build/$plugin" -G Ninja -DCMAKE_BUILD_TYPE=Release
    if ($LASTEXITCODE) { throw "$plugin configuration failed" }
    cmake --build "build/$plugin" --parallel 4
    if ($LASTEXITCODE) { throw "$plugin compilation failed" }
    cmake --install "build/$plugin" --prefix "$pwd/backend-target/release"
    if ($LASTEXITCODE) { throw "$plugin installation failed" }
}
ctest --test-dir build/core-repair -R '^cadence$' --output-on-failure
if ($LASTEXITCODE) { throw 'Repair cadence test failed' }

# Follow the imported DLLs of both the backend and dynamically loaded plugins.
# Never harvest arbitrary PATH entries, developer profiles or an installed app.
$runtime = New-Item -ItemType Directory build/runtime
$queue = [Collections.Generic.Queue[string]]::new()
# SDL2-compat opens SDL3 dynamically. It does not appear in the import table.
Copy-Item "$Msys\ucrt64\bin\SDL3.dll" $runtime.FullName
$queue.Enqueue("$Msys\ucrt64\bin\SDL3.dll")
$queue.Enqueue("$pwd\backend-target\release\moonlight-7.exe")
Get-ChildItem backend-target/release/core-plugins/*.dll | ForEach-Object { $queue.Enqueue($_.FullName) }
while ($queue.Count) {
    $file = $queue.Dequeue()
    $imports = & objdump -p $file
    if ($LASTEXITCODE) { throw "Cannot inspect $file" }
    foreach ($line in $imports) {
        if ($line -notmatch '^\s*DLL Name: (.+)$') { continue }
        $dll = $Matches[1].Trim()
        $source = Join-Path "$Msys\ucrt64\bin" $dll
        if ((Test-Path -LiteralPath $source) -and !(Test-Path -LiteralPath "$runtime\$dll")) {
            Copy-Item -LiteralPath $source -Destination $runtime.FullName
            $queue.Enqueue($source)
        }
    }
}
