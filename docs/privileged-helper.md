# Privileged helper (optional, signed builds only)

Today Hue changes icons of system-owned apps through the standard administrator prompt, once per batch.
Signed builds can instead install a small root helper once ("Allow changing all apps"), after which those
apps change without a password. **This is off by default** and stays off until the build is Developer ID
signed and the flag below is set.

## How it works

- `hue-helper --daemon` is a launchd daemon registered with `SMAppService.daemon(plistName:)`.
  Its plist, `Resources/signing/io.github.hina-kura49.hue.helper.plist`, is copied into
  `Hue.app/Contents/Library/LaunchDaemons/` only when `make-app.sh` runs with `PRIVILEGED_HELPER=1`.
- Settings › Permissions shows **Allow changing all apps…** only when that plist is bundled and Hue is signed
  with a Team ID. Clicking it calls `register()`; macOS asks for an administrator password once (or opens
  System Settings › General › Login Items, where the user switches Hue on).
- When the daemon is enabled, `IconApplier.systemAdmin` sends the same `HelperCommand`s over XPC
  (`HuePrivilegedHelperProtocol`) instead of running the administrator prompt. Otherwise nothing changes.
- **Uninstall the Hue helper** in the same section calls `unregister()`; Hue goes back to the prompt.

## Limits on the daemon

- It only accepts connections from code that satisfies
  `anchor apple generic and identifier "io.github.hina-kura49.hue" and certificate leaf[subject.OU] = "<its own Team ID>"`
  (`NSXPCConnection.setCodeSigningRequirement`). The Team ID is read from the daemon's own signature, so
  nothing is hard-coded. An ad-hoc signed daemon has no Team ID and refuses to start.
- The app likewise only talks to a daemon signed as `io.github.hina-kura49.hue.helper` by the same Team.
- It understands only `set-icon <app> <prepared folder>` and `remove-icon <app> <date>`, validated by the
  same `HelperCommand` / `CustomIconFS.validateTarget` code as the prompt path: the target must be a real (non-symlink) `.app`
  directly in (or one folder below) `/Applications` or the **calling user's** `~/Applications`.

## Turning it on

1. Make sure releases are signed and notarized (docs/signing.md).
2. Set the repository variable `HUE_PRIVILEGED_HELPER` to `1` (Settings › Secrets and variables › Actions ›
   Variables). The release workflow then builds with `PRIVILEGED_HELPER=1` — only for notarized builds.
   Locally: `SIGN_IDENTITY=… PRIVILEGED_HELPER=1 ./scripts/make-app.sh`.
3. Test on a clean Mac: Settings › Permissions › Allow changing all apps…, approve, change an App Store app's
   icon (no prompt), then Uninstall and confirm the prompt comes back.

## Not done yet

- The background agent still lists system-owned apps instead of re-applying them silently, even with the
  helper installed. That can change after the helper has been tested on signed builds.
- Upgrades: `version(withReply:)` exists so a later Hue can detect an outdated daemon and re-register it.
