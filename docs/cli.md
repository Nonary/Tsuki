# Command-line entry points

The packaged Windows `tsuki.exe` opens the adjacent `UI/Tsuki.exe`
for these assisted operations and waits for its result:

```text
tsuki pair [IP[:PORT] | --search]
tsuki start (IP[:PORT] | --search) APP-ID-OR-TITLE
tsuki quit --search
```

Search is a bounded local network browse. Choose an address explicitly from
saved and discovered entries, or type an IPv4 address. Advertisements are not
identity or pairing evidence. Select the intended host and enter the client’s four-digit PIN on that
host’s PIN page. The client obtains the host ID and certificate during pairing
and pins the certificate for subsequent connections. No ID or fingerprint
entry is needed in the launcher. Close the result to return the command's exit status.

Start selects a decimal app ID or a unique exact title from the authenticated
catalog, including locally hidden apps. Use the app ID for duplicate titles
or titles consisting only of digits. Start uses the endpoint's stream profile
and the usual launcher segue. When a connected session ends cleanly, the GUI
exits successfully instead of opening the library. Cancelling before connection
or a playback error is not a successful session. Local disconnect leaves the
host app alone.

`tsuki quit IP[:PORT]` uses the authenticated pairing to end the running app. On Windows, `quit --search` loads the selected host's library and asks for confirmation. `start` resumes the selected app if the paired host reports it running. It will not quit another app to start your selection. For direct `stream` commands, `--launch` and `--resume` can require one action rather than choosing from current host status. See [transport selection](../sdk/runtime/stream-providers.md#choosing-a-gamestream-transport).

`tsuki list-apps IP[:PORT]` uses the saved pairing and pinned HTTPS. It
writes one full decimal ID, tab and quoted, escaped title per app to stdout;
an empty catalog produces no output. It does not open a GUI. The original
`list` command retains its host status header. On Linux, `pair IP[:PORT]` runs the same PIN flow in the terminal. For an
independent identity check on either platform, use `pair IP[:PORT] HOST-ID
SHA256-FINGERPRINT` with values verified on the host. This explicit form
and `stream IP[:PORT] APP-ID` do not require a launcher.

## Select a desktop

For a paired Amaterasu console with [Multiseat](plugins.md#multiseat) and a managed desktop, run `tsuki stream IP:PORT APP-ID --seat=isolated`. The client checks the selected game against the paired library and asks the isolated session whether to launch or resume. A refusal stops the request. Use `--seat=console` to explicitly select the console. A legacy `--seat=isolated:PORT` requires an independently paired host on that port.

## Check fixture cadence

For a local diagnostic, `tsuki video-fixture CLIP --absolute-pacing` counts elapsed deadlines before each wait at the configured frame rate. Combine it with `--wayland-feedback` for a [Wayland trace](linux-runbook.md#check-wayland-presentation-feedback).

## Forward a USB device

For [gamepad translation](windows-media.md#gamepad-input-on-linux-and-windows),
leave `TSUKI_USBIP_DEVICE` unset. The Mac host creates the virtual controller
through its bundled receiver. The following option forwards a physical device.

For a paired host with USB/IP enabled, start a local USB/IP exporter for one
device. Set `TSUKI_USBIP_DEVICE` for the Tsuki process using the
[SDK format](../sdk/runtime/README.md#forward-a-selected-usb-device). For example,
with the exporter on `127.0.0.1:3240`, bus `1-2.3` and USB IDs `054c:0ce6`:

```sh
TSUKI_USBIP_DEVICE=192.0.2.3:47989,3240,1-2.3,054c:0ce6 tsuki stream 192.0.2.3:47989 1 --pad=0,0,0,0
```

Use the paired host's GameStream HTTP address and port. The selection applies
to each matching stream while the variable is set. Only forward devices you
want that host to control. For a gamepad, give the exporter exclusive access
before starting Tsuki. The second `--pad` field disables the forced virtual
controller when set to zero. Windows normally enables it. The client still routes
controllers visible to SDL. Leave the variable unset to disable forwarding.

## Check DualSense waveform delivery

Connect a DualSense before starting a stream for automatic playback on a supported client. For a test without a gamepad, set `TSUKI_HAPTICS_PROBE=1` only for the Tsuki process. This selects the [SDK synthetic controller](../sdk/runtime/README.md#receive-dualsense-waveform-haptics) in place of physical gamepads. Trigger a waveform effect on the host. Tsuki prints `[input] haptics probe` counts on the first nonzero packet and at shutdown. The report includes left and right active frames, simultaneous frames and the first active side. For a macOS host, use the [CoreAudio channel check](../sdk/modules/host/input-devices/macos/hal/README.md#connect-and-verify) during the stream. Leave the variable unset for normal gamepad input and playback.

## Plugin settings

Press **Ctrl+Shift+P** in the launcher to open the host editor. If the launcher
scene is unavailable, run `tsuki-launcher --plugin-settings [PLUGIN-ID]` on Linux
or `UI\Tsuki.exe --plugin-settings [PLUGIN-ID]` on Windows. Both use the same
store as the backend.

```text
tsuki plugins manage state
tsuki plugins auto-update
tsuki plugins manage save-settings PLUGIN-ID PAGE-REVISION JSON
tsuki plugins check-media
```

Run `plugins auto-update` for a single [signed plugin update check](plugins.md#automatic-updates).
The JSON result includes the number of updated plugins in `updated`. This command
leaves the launcher's schedule and preferences unchanged.

Read `state.settings.pages` for each owner's field definitions, current values
and edit revision. Save the complete override object as a single JSON argument.
Use `{}` to reset that owner. A stale revision requires a fresh read. Saving a
page leaves enablement and running sessions unchanged. See the
[portable settings protocol](plugin-protocol.md#portable-plugin-settings) and
[Python example](../sdk/client/examples/providers/settings.py). The media check loads
the selected package libraries for an ABI check without opening any devices. For trusted native providers, use [native mode](core-plugins.md#choosing-the-execution-mode).

## Offline verification

```sh
cargo test --workspace --offline --locked
project="$PWD/ui/windows/tests/cli.pro"; build=$(mktemp -d)
(cd "$build" && qmake6 "$project" && make && QT_QPA_PLATFORM=offscreen ./cli)
```
