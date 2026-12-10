# Installing on an iPhone

LYRA isn't on the App Store. You build it yourself and sign it with your own Apple Account. A free Personal Team
works. This is the setup used for the project's own device testing.

## Requirements

- A Mac with Xcode 27.2 or later.
- An iPhone that supports Apple Intelligence, on iOS 26 or later, with Apple Intelligence turned on. Without it the
  app still runs, but on-device conversation is unavailable and the app says so.
- A USB cable for the first install.

## 1. Signing (one time)

Your team ID must never be committed. It goes in a git-ignored file at the repository root:

```sh
echo 'DEVELOPMENT_TEAM = ABCDE12345' > Local.xcconfig   # your 10-character team ID
```

To find the ID, open Xcode → Settings → Accounts, sign in, and select your Personal Team.
`.gitignore` already excludes `Local.xcconfig`, `*.local.xcconfig`, provisioning profiles and certificates, and
`scripts/repo-audit.sh` fails CI if a team ID ever appears in the project file.

The bundle identifiers are `app.lyra.prototype.k7q2` (app) and `app.lyra.prototype.k7q2.controls` (Control Center
extension). If Xcode says an identifier isn't available for your team, change both in the targets' *Signing &
Capabilities* (keep the `.controls` suffix on the extension) and the identifier at the end of
`scripts/install-iphone.sh`. Don't commit that change.

## 2. Prepare the iPhone

1. Connect the iPhone by cable, unlock it, and tap *Trust This Computer*.
2. Turn on *Settings → Privacy & Security → Developer Mode*. The phone restarts and asks you to confirm.

## 3. Build, install and launch

```sh
scripts/install-iphone.sh
```

The script finds the connected iPhone, builds a signed Debug build with your team, checks the signature with
`codesign --verify`, installs it with `devicectl`, and launches it. You can also run the **LYRA** scheme from
Xcode with the iPhone selected.

On first launch iOS may block the app until you trust the developer:
*Settings → General → VPN & Device Management →* your Apple Account → *Trust*.

## Free Personal Team limits

- Builds expire after **7 days**. Run the script again to reinstall. Your settings are kept.
- Only a few apps can be signed per week with a free team.
- Some capabilities that need a paid membership aren't used by LYRA, so the free team is enough.

## Troubleshooting

| Problem | What worked |
|---|---|
| "No connected iPhone" | Use a cable, unlock the phone and trust the Mac. `xcrun devicectl device info details --device <name>` should show *Pairing State: paired* and *Transport Type: wired* |
| `devicectl list devices` says "available (paired)" while the cable is in | Normal: the developer tunnel opens only when a tool needs it. The install script reads the JSON output for this reason |
| Install succeeds but the app won't open ("Unable to verify app") | Trust the developer (above). If it still fails: turn Developer Mode off, restart, turn it back on |
| `Provisioning profile … doesn't include` errors | Check `Local.xcconfig` has the right team, then build once from Xcode so it can create the profile |
| Voice screen says speech isn't available | Allow Microphone and Speech Recognition from the voice screen's "Allow" button. LYRA never downloads speech assets itself |
