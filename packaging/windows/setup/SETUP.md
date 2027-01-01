# Maintaining Windows Setup

TsukiSetup.exe combines an evergreen WPF bootstrapper and a WiX payload. The same verified payload supports All users and Portable.

## Build environment

Use 64-bit Windows PowerShell 5.1, .NET Framework 4.8 or later with WPF, the Roslyn C# compiler from Visual Studio Build Tools, and the x64 .NET runtime for the WiX build tool. The reproducibility run used Roslyn 4.14.0 and .NET 8.0.21. End users need no SDK or separate .NET 8 install. The target is x64 Windows 10 build 19041 or newer with .NET Framework 4.8.

Place the following unmodified NuGet packages in the directory supplied to -Tools. The build checks their SHA-256 digests before extraction. It uses local tools only and never signs or publishes.

| NuGet package | SHA-256 |
| --- | --- |
| wixtoolset.sdk.5.0.2.nupkg | e0f1f6003babb38772e5791b0f41705dd324c74dced9da5f6e67d20a411867d8 |
| wixtoolset.firewall.wixext.5.0.2.nupkg | c9a1c99afab82225127b34036b719dea6c98c451e21b341ae1c62a674d0ba5ef |

Run the command in README.md from an ordinary account. Choose a new output directory outside the input tree. Keep the checked input packages, tool versions and exact setup source to reproduce a build. File sorting, cabinet input dates, MSI summary timestamps, storage timestamp, component IDs, package IDs and compiler output are deterministic for fixed inputs and tools. The script checks that the stage does not change while binding. Never normalize a signed MSI.

The deliverable is the single Setup.exe named in README.md. It embeds Payload.msi, a per-file SHA-256 list, the WPF view and branding. Keep files.sha256 and the unsigned MSI digest for verification. Do not distribute the build directory or any test fixture.

## Update policy

Version 1.0.0 is the first release. Keep UpgradeCode, Folder and the product-specific HKLM setup key stable. Use a higher three-part PackageVersion for each future public build. A matching package enters maintenance. A conflicting package with the same version or a newer installed release blocks replacement. The wrapper and embedded MSI apply the same ordering. The Version field is the display version. The build accepts a -PackageVersion override.

Keep the release asset name TsukiSetup.exe and the Nonary/Tsuki repository stable. Publish an immutable release with its SHA-256 digest and a matching three-part version on the setup file. Setup uses the SDK installer selector and verifies the size, digest, product and version before handing off with /bundled. Failure to check online leaves retry and offline choices available. Maintenance actions never need a network connection.

All users defaults to Program Files. A new installation requires an empty or missing local folder. The per-machine MSI owns shortcuts, application registration, selected network rules and rollback. The wrapper checks for a running app and declines files-in-use requests. Uninstall before moving this installation.

Portable accepts a fixed or removable drive. Setup reads the embedded cabinets through Windows Installer's read-only database API and SetupAPI. It never executes an MSI action. The manifest maps file identifiers to paths and hashes. A temporary folder holds files until verification succeeds. The portable copy has no shortcut, firewall rule, registration or automatic MSI updater. Its channel is queued in data\setup.ini. The SDK portable.dat marker selects folder-local module and plugin state. The Qt launcher stores settings there before initializing plugins. Pairing credentials stay device-local.

The MSI replaces the older release immediately after InstallInitialize, inside the transaction. Setup keeps the exact source MSI under the installing user's LocalAppData in a product-specific Setup directory. Its digest is registered by the machine installation. Before updating, the wrapper verifies and locks that source, checks its identity, then reads the previous file manifest from its Binary table. An absent or corrupt source stops the update. Run Repair with the installed version from the account performing the update to renew the source.

Windows Installer gets the first chance to restore changes. If an upgrade fails and the prior registration or files are missing, the wrapper can repair or reinstall only the verified previous package. It checks registration, features, the previous network and desktop choices and every previous file hash before reporting successful recovery. It will not remove an unexpected registration to force recovery. Failed verification after a committed installation is reported as a failure that needs Repair. The wrapper preserves the initial diagnostic and logs separate recovery transactions alongside it. Removing the product through Windows Settings uses the standard MSI path. Use the wrapper for its extra checks, cache cleanup, reporting and guided recovery.

## Interaction and automation

Pick a release channel, then choose All users or Portable. Back preserves the options for a later handoff. Tab moves between controls. Alt+O opens Advanced for All users. Esc goes back or requests cancellation. Removal requires confirmation.

Use /install with /allusers (default) or /portable and an optional /dir "D:\Apps\Tsuki". Choose /channel Stable or /channel Pre-Release. Add /bundled to skip the online check. Setup applies the channel only after successful installation. The launcher asks the companion to apply it before its first scheduled module check. Operator-managed module sources remain authoritative.

All users also accepts /desktop or /nodesktop, /lan or /local and /autoupdates or /noautoupdates. New All users installations enable automatic installer updates on the selected channel by default for the installing account. Setup preserves a saved Off choice and keeps existing settings during maintenance. The per-user Start menu helper controls installer upgrades. Application release notifications are separate. Use /repair or /uninstall for local maintenance. /quiet, /qn and /silent suppress setup UI. Silent machine changes require an elevated session. /verify checks the embedded MSI digest. /extract new.msi writes the exact package without installing. /report new.json records the full result. File outputs require new paths.

The executable is a Windows GUI application. To wait reliably in PowerShell use Start-Process -Wait -PassThru. The report includes the action, package identity, State, OptionalComponent, VirtualDisplay, UsbIp, RestartRequired, original Diagnostic, Notice, Log and ExitCode. The legacy driver fields remain NotRequested for Tsuki. An MSI return of zero with an actual repair error is a failure. Invalid arguments return 87 before starting an operation. A malformed command or an unavailable report file can prevent a report from being written.

| State | Meaning |
| --- | --- |
| Success | Exit 0. A retained component is identified separately with its notice. |
| Attention | Exit 0 for a usable install with a warning. Read the report. Unavailable means an optional component could not be verified. |
| RestartRequired | 3010 or 1641. Setup requests no automatic restart. |
| Cancelled | 1602 or 1223. A real error is still reported as a failure. |
| Failed | The original code or 1603 for a diagnostic accompanying an otherwise successful child exit. Other useful codes include 740 for elevation, 1605 for an absent product, 1618 for another transaction and 1638 for a version conflict. |
| RolledBack | The original nonzero exit, with the previous version verified. Resolve the reported issue before retrying. |

Logs are in a unique directory below the product's LocalAppData setup folder. Inspect the report's Log field or select View setup log. Review private paths before sharing any log. Copy details copies the visible diagnostic and notice.

## Tests

After a build, run the following on a clean Windows build worker with the same variables as in README.md. These two checks perform no installation. The smoke runner exercises the shipping entry point up to Cancel and compiles a separate WPF state harness. It produces PNGs at 100%, 150% and 200% rendering scales, including compact layouts. Offline tests cover version and release checks, option forwarding and handoff to an inert child process. Run ui/windows/tests/installer.pro with qmake and Qt Test to check channel application and moving portable settings.

    .\tests\Smoke.ps1 -Output $out -Compiler $csc
    .\tests\Inspect.ps1 -Output $out

Inspect checks the real verify and extract entry points, rejects overwrites and conflicting flags, decompiles the MSI, hashes every cabinet file, checks the recovery manifest, checks rule ownership and scope and reads the real upgrade sequence through Windows Installer. WiX may report WIX1060 when it exposes a firewall table as a custom table. The script checks that table directly.

Generate a disposable future version and an intentionally failing update with the following command. The outputs use this product's actual upgrade family. Never run these fixtures against a real installation.

    .\tests\MakeFixtures.ps1 -Output $out -Compiler $csc
    .\tests\Smoke.ps1 -Output "$out\next" -Compiler $csc -ScenariosOnly

The scenario run compiles the WPF harness against the future version metadata. It renders the update page without opening the test installer or installing a product.

To repeat the isolated Linux lifecycle check, copy the setup EXE and files.sha256 from the output, next and failure directories to a scratch folder with the same layout. Use a private x64 Windows dotnet.exe directory with the Microsoft.NETCore.App and Microsoft.WindowsDesktop.App 8.0.21 runtimes installed side by side. This is a test-only compatibility host for Wine. The shipping setup is unchanged. In a writable Linux scratch directory with Wine, Bash, Python 3 and sha256sum run

    bash /path/to/setup/tests/lifecycle.sh /path/to/fixture-folder /path/to/dotnet.exe

Use the shipping installer for the initial install, repair, recovery source and final clean removal. The next and failure fixtures use the following patch version.

The script creates a fresh Wine prefix with its own home and no desktop session, and places runtime configuration files beside test copies only. It exercises protected folders, unavailable and damaged recovery media, a failed upgrade after removal, full restoration, upgrades, blocked replacements, damaged-file repair, actual shortcut targets and changes, a restored Tsuki offline backend fixture, settings preservation, optional networking and clean removal. It expects Wine's unavailable firewall implementation. It leaves the private directory and reports for inspection.

Wine does not validate native Windows UAC, firewall policy, Windows Installer service rollback or hardware behavior. Before distribution, use a disposable Windows VM to test non-admin elevation and cancellation, successful private-network rules and removal, real version transitions, a blocked running application, MSI cancellation, Windows Settings removal, restart handling, first launch and moving a portable folder to a second PC. Never run this matrix on an active host or client.
