# Desktop releases

## Publish a version

On the [Desktop packages workflow](https://github.com/Nonary/Tsuki/actions/workflows/release.yml), select **Run workflow**, choose `main`, and enter a new three-part version such as `1.0.1`. Leave the version blank for a build-only run. Pull requests and pushes to `main` or `ci/**` also build without publishing.

The workflow stamps the Cargo manifest and lockfile, Qt launcher and Windows installer in disposable checkouts. It keeps the source branch unchanged. Use increasing versions within the MSI limits of `255.255.65535`. Setup protects installed copies against downgrades and conflicting builds of the same version.

After all five runners succeed, the publisher creates a draft for `v1.0.1` at the selected commit, uploads all six packages and `SHA256SUMS`, checks GitHub's SHA-256 digests, then publishes. Only the publisher gets write access. It uses the built-in GitHub token.

To write release notes yourself, you can instead publish a GitHub Release on a matching `vX.Y.Z` or `X.Y.Z` tag. The workflow then builds from that tag and attaches the files. The page will be visible while the builds run. Use the draft-first workflow above if release assets are immutable after publication. Use GitHub's prerelease checkbox for a preview with a distinct numeric version.

## Downloads

| Platform | File | Use |
| --- | --- | --- |
| Windows x64 | `Tsuki-Windows-x64-X.Y.Z-setup.exe` | Run [Tsuki Setup](../packaging/windows/setup/README.md). |
| Windows x64 portable | `Tsuki-Windows-x64-X.Y.Z-portable.zip` | Extract the entire folder, then start `UI\Moonlight7.exe`. Keep `portable.dat` beside the backend. Pairing remains tied to the user account. |
| macOS Apple Silicon | `Tsuki-macOS-arm64-X.Y.Z.dmg` | Open the image and drag Tsuki into Applications. |
| macOS Intel | `Tsuki-macOS-x64-X.Y.Z.dmg` | Use the image built for Intel. |
| Linux x86-64 | `Tsuki-Linux-x64-X.Y.Z.AppImage` | Make the file executable and run it. |
| Linux x86-64 and Steam Deck | `Tsuki-Linux-x64-X.Y.Z.flatpak` | Use `flatpak install --user ./Tsuki-Linux-x64-X.Y.Z.flatpak`. It keeps the existing `io.github.Nonary.Sooki` identity and uses KDE 6.11. |

The Windows ZIP and Setup use the same checked payload with the app-local Visual C++ runtime. The Linux packages include the PyroWave decoder, VRR and frame repair. macOS 13 and later use the SDL and FFmpeg playback path. The workflow uses ad hoc signing on macOS and does not notarize or Authenticode-sign the builds. Review the [component licensing notes](architecture.md) before public distribution.

## Verification and recovery

Download all six files and the checksum list into one directory and run `sha256sum -c SHA256SUMS`. For one file, compare its hash with its entry in the list. Build-only runs expose the files as Actions artifacts.

Inspect the failing step in Actions before retrying. No assets are uploaded until the package names and checksums pass verification. The publisher skips identical uploads and refuses to replace conflicting files. Re-run failed jobs to reuse successful builds. A retry can resume the GitHub Actions draft for the same commit and version. It refuses to publish drafts created by other accounts. The workflow never moves an existing tag.

Automated checks cover the backend fixture, provider loading, offscreen UI and package integrity. Qualify live playback and Windows install, upgrade and uninstall on representative machines separately.
