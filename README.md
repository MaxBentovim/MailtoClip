# MailtoClip

A minimal macOS app that registers as the system default email handler, intercepts
`mailto:` links, copies the recipient address(es) to the clipboard, and quits.

No window, no Dock icon, no menu bar item, no background process.

Useful if you read mail in a browser (or not at all) and are tired of email links
launching Apple Mail.

## Requirements

- macOS 13 (Ventura) or later.
- Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

There is no prebuilt download: MailtoClip is distributed as source and built on your
own Mac. That is deliberate. The app is ad-hoc signed rather than signed with an Apple
Developer ID, so a downloaded copy would be blocked by Gatekeeper, whereas a copy you
build yourself is not.

## Build

```bash
git clone https://github.com/<your-username>/MailtoClip.git
cd MailtoClip
./build.sh          # produces build/MailtoClip.app
```

The bundle is ad-hoc signed; because it is built locally it carries no quarantine
attribute, so Gatekeeper will not block it.

## Install

```bash
./install.sh        # copies to /Applications and registers with LaunchServices
```

The app must live somewhere stable — `/Applications` — because LaunchServices records
its path. Moving it later breaks the association.

## Setting it as the default email app

This step is manual.

- **macOS Sequoia and later:** System Settings → Default Apps → Email → MailtoClip.
- **Older macOS:** open Mail, then Mail → Settings → General → Default email reader →
  MailtoClip. If the dropdown is greyed out, Mail needs at least one account
  configured; add a throwaway account, change the setting, then remove the account.

## Verification

```bash
open "mailto:alice@example.com,bob@example.com?subject=test"
pbpaste   # expect: alice@example.com, bob@example.com
```

Then check the real path: click an email address on a web page in Safari. Confirm no
Mail window opens, no Dock icon appears, and the address is on the clipboard.

Parsing rules can be checked on their own, without installing:

```bash
./build/MailtoClip.app/Contents/MacOS/MailtoClip --selftest
```

## Recipient parsing

| Input | Clipboard result |
|---|---|
| `mailto:alice@example.com` | `alice@example.com` |
| `mailto:alice@example.com?subject=Hi` | `alice@example.com` |
| `mailto:alice@example.com,bob@example.com` | `alice@example.com, bob@example.com` |
| `mailto:?to=alice@example.com` | `alice@example.com` |
| `mailto:alice@example.com?to=bob@example.com` | `alice@example.com, bob@example.com` |
| `mailto:Alice%20Smith%3Calice@example.com%3E` | `Alice Smith <alice@example.com>` |
| `mailto:` (empty) | no-op: the clipboard is left untouched and no HUD appears |

A recipient written as a display name jammed against a bracketed address
(`Alice Smith<alice@example.com>`) gets a space inserted before the `<`. This applies
only when there is a non-empty display name immediately before the bracket and the
element ends with `>`; a bare `<alice@example.com>` and an already-spaced form are left
as they are.

`cc`, `bcc`, `subject`, `body` and any other query parameters are ignored entirely.
Recipients are trimmed, empties dropped, duplicates removed preserving order, and the
result joined with `", "`.

## Confirmation

Copying flashes a small "Copied" HUD in the middle of the screen for about a second,
then fades out. It is a non-activating panel: it never takes keyboard focus, never
appears in the Dock, and ignores the mouse, so it cannot interrupt what you are doing.

macOS has no public API for the system copy/volume-style overlay, so this is a custom
panel styled to resemble it.

To suppress it:

```bash
defaults write com.bentovim.mailtoclip ShowHUD -bool false
```

To restore the default (on):

```bash
defaults delete com.bentovim.mailtoclip ShowHUD
```

That is the only configuration surface in the app. With the HUD off there is no
confirmation feedback at all — the address is still copied.

## Notes

- macOS updates occasionally reset the default email app back to Mail. This is expected,
  not a bug — set it back the same way.
- If MailtoClip doesn't appear in the default-app picker, the usual cause is a stale
  LaunchServices cache. Re-run `./install.sh`, which re-runs `lsregister -f`.
- To revert: System Settings → Default Apps → Email → Mail.

## Uninstall

Set the default email app back to Mail (or another client) first, then:

```bash
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u /Applications/MailtoClip.app
rm -rf /Applications/MailtoClip.app
defaults delete com.bentovim.mailtoclip 2>/dev/null || true
```

## Privacy

MailtoClip makes no network connections and stores nothing; the only thing it
touches is the clipboard. The source is one file, `Sources/main.swift`, short enough to
read in a few minutes.

## Design notes

[`docs/SPEC.md`](docs/SPEC.md) is the original implementation spec, including the
deliberate non-goals.

## License

MIT. See [LICENSE](LICENSE).
