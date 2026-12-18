# MailtoClip — implementation spec

> Design notes: the original spec MailtoClip was built from. Kept for reference; where it and the README differ, the README describes the shipped app.

A minimal macOS app that registers as the system default email handler, intercepts
`mailto:` links, copies the recipient address(es) to the clipboard, and quits.

## Goals

- Clicking an email address anywhere on the system copies the address to the clipboard.
- Nothing else happens: no window, no Dock icon, no menu bar item, no background process.
- Buildable from the command line with only Xcode Command Line Tools. No Xcode project,
  no Apple Developer account, no notarization.

## Non-goals

Do not implement any of these, even if they seem like obvious improvements:

- Rules, routing, preferences, or a settings UI.
- Copying subject/body/cc/bcc. Recipients only.
- Composing or sending mail.
- Launch-at-login or any persistent process.
- Sandboxing or entitlements.
- Analytics, update checks, or network access of any kind.

## Deliverable

```
mailtoclip/
  Sources/main.swift
  Info.plist
  build.sh
  install.sh
  README.md
```

`build.sh` produces `build/MailtoClip.app`. `install.sh` copies it to `/Applications`
and registers it with LaunchServices.

## Behavior

1. App is launched by LaunchServices with a `mailto:` URL.
2. Parse recipients out of the URL (rules below).
3. Write them to `NSPasteboard.general` as a plain string.
4. Show a brief "Copied" HUD as confirmation (see Feedback).
5. Terminate.

If the app launches with no URL (e.g. someone double-clicks it in Finder), it must
terminate silently after a short delay rather than sitting idle.

## Recipient parsing

Handle these forms. This is the part most likely to be gotten wrong, so implement it
against the cases listed and add unit-style assertions in a `#if DEBUG` block or a
`--selftest` flag.

| Input | Clipboard result |
|---|---|
| `mailto:alice@example.com` | `alice@example.com` |
| `mailto:alice@example.com?subject=Hi` | `alice@example.com` |
| `mailto:alice@example.com,bob@example.com` | `alice@example.com, bob@example.com` |
| `mailto:?to=alice@example.com` | `alice@example.com` |
| `mailto:alice@example.com?to=bob@example.com` | `alice@example.com, bob@example.com` |
| `mailto:Alice%20Smith%3Calice@example.com%3E` | `Alice Smith <alice@example.com>` |
| `mailto:` (empty) | no-op: don't touch the clipboard, don't show the HUD |

Implementation notes:

- Build `URLComponents(string: url.absoluteString)`. For `mailto:` URLs the recipient
  list lands in `.path`, already percent-decoded. Do not decode it a second time.
- Split `.path` on `,`, then append any `to=` query items (also split on `,`).
- Trim whitespace on each element. Then, if an element is a display name jammed
  against a bracketed address (`Alice Smith<a@b>`), insert a space before the `<`.
  Only when there is a non-empty display name immediately before the bracket and the
  element ends with `>`; leave a bare `<a@b>` and an already-spaced form alone.
  Percent-decoding alone does not produce this space -- it is a normalisation step.
- Drop empties; de-duplicate while preserving order.
- Join with `", "`.
- Ignore `cc`, `bcc`, `subject`, `body`, and any other query parameters entirely.

Clipboard write:

```swift
let pb = NSPasteboard.general
pb.clearContents()
pb.setString(text, forType: .string)
```

## URL delivery

Implement `NSApplicationDelegate.application(_:open:)` to receive the URLs.

Also install the legacy Apple Event handler in `applicationDidFinishLaunching` as a
belt-and-braces fallback, since delivery timing on cold launch has historically been
inconsistent:

```swift
NSAppleEventManager.shared().setEventHandler(
    self,
    andSelector: #selector(handleGetURL(_:withReply:)),
    forEventClass: AEEventClass(kInternetEventClass),
    andEventID: AEEventID(kAEGetURL)
)
```

Guard against handling the same URL twice if both paths fire.

Set a 2-second watchdog timer at launch that calls `NSApp.terminate(nil)`. Cancel it
once a URL has been handled; the handler then terminates on its own after a 400 ms
delay so the confirmation sound can finish.

## Feedback

No notifications — `UNUserNotificationCenter` needs a permission prompt and behaves
unreliably for locally-signed bundles. No sound either.

Show a small "Copied" HUD instead: a borderless `NSPanel` with the `.nonactivatingPanel`
style mask, displayed with `orderFrontRegardless()`, fading in over 0.12s, holding 0.75s,
and fading out over 0.22s before the app terminates. macOS exposes no public API for the
system copy/volume-style overlay, so this is a custom panel styled to resemble it.

It must never take focus and never appear in the Dock. `.nonactivatingPanel` plus
`orderFrontRegardless()` (never `makeKeyAndOrderFront`) covers the first;
`ignoresMouseEvents` keeps it from swallowing clicks.

Make it suppressible via `defaults write <bundle-id> ShowHUD -bool false`, read with
`UserDefaults.standard.object(forKey:)` so the default when unset is "on". That is the
only configuration surface in the app.

## Info.plist

Use this verbatim, substituting the bundle identifier. `LSUIElement` is what keeps the
app out of the Dock; `CFBundleURLTypes` is what makes it appear in the system's email
default-app picker.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                  <string>MailtoClip</string>
    <key>CFBundleDisplayName</key>           <string>MailtoClip</string>
    <key>CFBundleExecutable</key>            <string>MailtoClip</string>
    <key>CFBundleIdentifier</key>            <string>com.bentovim.mailtoclip</string>
    <key>CFBundlePackageType</key>           <string>APPL</string>
    <key>CFBundleShortVersionString</key>    <string>1.0</string>
    <key>CFBundleVersion</key>               <string>1</string>
    <key>LSMinimumSystemVersion</key>        <string>13.0</string>
    <key>LSUIElement</key>                   <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>       <string>Mail Address</string>
            <key>CFBundleTypeRole</key>      <string>Viewer</string>
            <key>CFBundleURLSchemes</key>
            <array><string>mailto</string></array>
        </dict>
    </array>
</dict>
</plist>
```

## build.sh

Assemble the bundle by hand — no Xcode project, no Swift Package Manager (SPM cannot
produce a `.app`).

```bash
#!/usr/bin/env bash
set -euo pipefail
APP="MailtoClip"
OUT="build/${APP}.app"
rm -rf build
mkdir -p "${OUT}/Contents/MacOS" "${OUT}/Contents/Resources"
swiftc -O -framework AppKit -o "${OUT}/Contents/MacOS/${APP}" Sources/main.swift
cp Info.plist "${OUT}/Contents/Info.plist"
codesign --force --sign - "${OUT}"
echo "Built ${OUT}"
```

Ad-hoc signing (`--sign -`) is sufficient. The bundle is built locally so it carries no
quarantine attribute and Gatekeeper will not block it.

## install.sh

```bash
#!/usr/bin/env bash
set -euo pipefail
rm -rf /Applications/MailtoClip.app
cp -R build/MailtoClip.app /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f /Applications/MailtoClip.app
echo "Installed. Now set it as the default email app (see README)."
```

The app must live somewhere stable — `/Applications` — because LaunchServices records
its path. Moving it later breaks the association.

## Setting it as default

Manual, and this should be documented in the README rather than automated:

- macOS Sequoia and later: System Settings → Default Apps → Email → MailtoClip.
- Older macOS: open Mail, then Mail → Settings → General → Default email reader →
  MailtoClip. If the dropdown is greyed out, Mail needs at least one account
  configured; add a throwaway account, change the setting, then remove the account.

Optionally add a `--set-default` flag that calls
`NSWorkspace.shared.setDefaultApplication(at:toOpenURLsWithScheme:)` (macOS 14+). It
triggers a system confirmation dialog. Nice to have, not required.

## Verification

Include these in the README as a smoke test:

```bash
open "mailto:alice@example.com,bob@example.com?subject=test"
pbpaste   # expect: alice@example.com, bob@example.com
```

Then check the real path: click an email address on a web page in Safari. Confirm no
Mail window opens, no Dock icon appears, and the address is on the clipboard.

## Pitfalls

- **Do not** call `NSApp.setActivationPolicy(.regular)`. That produces a Dock icon.
  Windows themselves are fine: under `LSUIElement` the app runs as `.accessory`, where a
  non-activating panel ordered front produces no Dock icon and steals no focus. Verify
  with `NSRunningApplication.activationPolicy` — it must report `.accessory`.
- **Do not** enable App Sandbox. It adds entitlement requirements for no benefit here.
- If the app doesn't appear in the default-app picker, the usual cause is a malformed
  `CFBundleURLTypes` entry or a stale LaunchServices cache. Re-run `lsregister -f`.
- macOS updates occasionally reset the default email app back to Mail. Note this in the
  README so it isn't mistaken for a bug.
- To revert: System Settings → Default Apps → Email → Mail.

## Scope check

If the finished `main.swift` is more than roughly 200 lines, something has been added
that isn't in this spec. Remove it. (The HUD accounts for about 70 of those; the parsing
and app-lifecycle code should stay near 120.)
