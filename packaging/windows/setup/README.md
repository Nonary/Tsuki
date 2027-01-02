# Tsuki Setup

Builds the x64 Windows installer for the Tsuki streaming client. The output is **TsukiSetup.exe**. The launcher, backend, setup and MSI share release version 1.0.10-beta.2. Version 1.0.0 was the first release. Newer and conflicting same-version builds remain protected.

| Setting | Value |
| --- | --- |
| All users default | %ProgramFiles%\Tsuki |
| Portable default | %USERPROFILE%\Tsuki Portable |
| Shortcut | Tsuki, targeting UI\Tsuki.exe |
| Upgrade family | {A34883C8-BF6A-42E6-9396-4138E949873D} |
| Machine options | HKLM\SOFTWARE\Tsuki\Setup |
| Pairing profile | %LOCALAPPDATA%\tsuki |

**All users** creates a Start menu entry and defaults to a desktop shortcut. Advanced starts collapsed. It offers private-profile, local-subnet TCP and UDP rules for discovery (on by default) and automatic installer upgrades after a clean exit (on by default for the installing account). The MSI stores the chosen folder for updates, repair and recovery. Neither mode installs a service, driver or sign-in task.

**Portable** reads the MSI as a file archive. It checks the embedded payload and each unpacked file, omits the machine installer helper and creates portable.dat. Open UI\Tsuki.exe. Keep the entire directory together. The launcher, plugin and module settings live in data. Pairings remain in the Windows profile. For a first migration from a legacy portable build, extract to a fresh folder and move the previous data folder with Tsuki closed. The [frozen bootstrap](../../../bootstrap/README.md) accepts subsequent signed application updates in place.

## Prepare the checked stage

Build in a separate clean staging copy. The package named tsuki in client/Cargo.toml and its entry in Cargo.lock must both have version 1.0.10-beta.2. Keep the package name, pairing profile and integration paths. The backend and Qt About screen take their version from that package. Set the matching Windows resource at qmake time from the ui\windows\out directory.

    qmake ..\ui.pro VERSION=1.0.10
    nmake /nologo

For SDL2-compat, include the matching x64 SDL3.dll beside SDL2.dll at the package root. The backend loads this dependency dynamically. The Qt launcher keeps its own copy under UI.

The setup build rejects a stale Tsuki executable with different Windows product metadata. Ensure the companion and backend EXEs come from the same offline Cargo build.

Use the project's existing Windows workspace layout with matching Qt, SDL, FFmpeg, media plugins and application builds. The tracked release helper now accepts a fresh output directory name with -StageOnly. From the workspace after building the backend, launcher, VRR, video repair and Pyro modules, run

    .\ui\windows\install-rebuild.ps1 -RuntimePackage C:\work\verified-runtime -StageOnly -UseBuiltPyro -StageOutput TsukiStage

The helper runs its existing offline plugin, backend and offscreen Qt checks before retaining the staged copy. It refuses an existing output and returns before firewall, shortcut and deployment changes. This staging mode is distinct from the helper's normal deployment mode.

## Sign the application image

Copy the x64 app-local CRT files listed in build.ps1 to both TsukiStage and TsukiStage/UI. Include libexec/streaming-peer-worker.exe. Use the [frozen bootstrap and updater](../../../bootstrap/README.md) with a protected signing credential. From the Tsuki root, run

    python -B packaging/frozen.py windows TsukiStage TsukiSealed --version 1.0.10-beta.2 --bootstrap "$bin" --sequence "$sequence" --signing-key "$credential" --feed "$feed"

## Build

Set the paths for your tools, verified stage and licensed Microsoft Visual C++ 2022 x64 redistributable directory. See [SETUP.md](SETUP.md) for prerequisites. Run from this directory in Windows PowerShell.

    $csc = 'C:\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
    $tools = 'C:\work\tools'
    $stage = 'C:\work\TsukiSealed'
    $crt = 'C:\BuildTools\VC\Redist\MSVC\14.44.35112\x64\Microsoft.VC143.CRT'
    $out = 'C:\work\tsuki-setup'
    .\build.ps1 -Stage $stage -Output $out -Compiler $csc -Tools $tools -Crt $crt
    .\tests\Inspect.ps1 -Output $out
    .\tests\Smoke.ps1 -Output $out -Compiler $csc
    .\tests\Runtime.ps1 -Output $out

The packaging copy replaces the secondary VC runtime installer with Microsoft's app-local x64 CRT DLLs beside both launch targets. No global runtime update is performed. The test uses a separate copy of the exact resulting payload, a fresh portable profile, a system-only PATH and the offscreen Qt backend. It checks the companion, renderer binding, pacing ABI, media and launcher settings. This does not exercise playback.

For a read-only integrity check of the EXE, run

    $exe = Join-Path $out 'TsukiSetup.exe'
    $p = Start-Process $exe -ArgumentList '/verify /report tsuki-verify.json' -WorkingDirectory $out -PassThru -Wait
    $p.ExitCode

Open the EXE for guided setup. For unattended use, supply /quiet /install. All users requires an elevated session. Use /portable /dir "D:\Tsuki" to create a portable copy. Add /bundled to skip release discovery. Review [SETUP.md](SETUP.md) for status, recovery, removal and disposable tests.
