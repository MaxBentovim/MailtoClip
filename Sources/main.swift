import AppKit

// MARK: - Recipient parsing

// "Alice Smith<a@b>" -> "Alice Smith <a@b>". Only when a non-empty display name sits
// directly against the bracket; a bare "<a@b>" or an already-spaced form is untouched.
func spaceBeforeBracket(_ s: String) -> String {
    guard s.hasSuffix(">"), let lt = s.firstIndex(of: "<"), lt != s.startIndex else { return s }
    let name = s[s.startIndex..<lt]
    guard let last = name.last, !last.isWhitespace else { return s }
    return String(name) + " " + String(s[lt...])
}

func recipients(from url: URL) -> String {
    guard let comps = URLComponents(string: url.absoluteString) else { return "" }
    // For mailto: URLs the recipient list lands in .path, already percent-decoded.
    var parts = comps.path.components(separatedBy: ",")
    for item in comps.queryItems ?? [] where item.name == "to" {
        parts += (item.value ?? "").components(separatedBy: ",")
    }
    var seen = Set<String>()
    var out: [String] = []
    for part in parts {
        let trimmed = spaceBeforeBracket(part.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
        out.append(trimmed)
    }
    return out.joined(separator: ", ")
}

// MARK: - Self test

func runSelfTest() -> Bool {
    let cases: [(String, String)] = [
        ("mailto:alice@example.com", "alice@example.com"),
        ("mailto:alice@example.com?subject=Hi", "alice@example.com"),
        ("mailto:alice@example.com,bob@example.com", "alice@example.com, bob@example.com"),
        ("mailto:?to=alice@example.com", "alice@example.com"),
        ("mailto:alice@example.com?to=bob@example.com", "alice@example.com, bob@example.com"),
        ("mailto:Alice%20Smith%3Calice@example.com%3E", "Alice Smith <alice@example.com>"),
        ("mailto:Alice%20Smith%20%3Calice@example.com%3E", "Alice Smith <alice@example.com>"),
        ("mailto:%3Calice@example.com%3E", "<alice@example.com>"),
        ("mailto:", ""),
    ]
    var ok = true
    for (input, expected) in cases {
        let actual = URL(string: input).map(recipients(from:)) ?? ""
        if actual == expected {
            print("PASS  \(input)  ->  <\(actual)>")
        } else {
            ok = false
            print("FAIL  \(input)\n      expected <\(expected)>\n      actual   <\(actual)>")
        }
    }
    print(ok ? "All \(cases.count) cases passed." : "Self test FAILED.")
    return ok
}

// MARK: - Confirmation HUD

// macOS has no public "Copied" overlay, so this is a small imitation of the system HUD:
// a non-activating panel, shown with orderFrontRegardless() so it never takes focus.
// Under LSUIElement the app is .accessory, so this produces no Dock icon.
func showCopiedHUD(completion: @escaping () -> Void) {
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        ?? NSScreen.main
    guard let area = screen?.visibleFrame else { completion(); return }

    let size = NSSize(width: 168, height: 52)
    let frame = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                       width: size.width, height: size.height)
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.isFloatingPanel = true
    panel.level = .statusBar
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    panel.appearance = NSAppearance(named: .vibrantDark)
    panel.alphaValue = 0

    let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
    blur.material = .hudWindow
    blur.blendingMode = .behindWindow
    blur.state = .active
    blur.wantsLayer = true
    blur.layer?.cornerRadius = 14
    blur.layer?.masksToBounds = true

    let check = NSImageView()
    check.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied")
    check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
    check.contentTintColor = .white

    let label = NSTextField(labelWithString: "Copied")
    label.font = .systemFont(ofSize: 15, weight: .semibold)
    label.textColor = .white

    let stack = NSStackView(views: [check, label])
    stack.orientation = .horizontal
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    blur.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: blur.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: blur.centerYAnchor),
    ])

    panel.contentView = blur
    panel.orderFrontRegardless()

    NSAnimationContext.runAnimationGroup({ ctx in
        ctx.duration = 0.12
        panel.animator().alphaValue = 1
    }, completionHandler: {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                completion()
            })
        }
    })
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var watchdog: Timer?
    private var handled = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        watchdog = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { _ in
            NSApp.terminate(nil)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { handle(url) }
    }

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string) else { return }
        handle(url)
    }

    private func handle(_ url: URL) {
        guard !handled else { return }   // both delivery paths may fire for one URL
        handled = true
        watchdog?.invalidate()
        watchdog = nil

        let quitSoon = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) } }

        let text = recipients(from: url)
        guard !text.isEmpty else { quitSoon(); return }

        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)

        if UserDefaults.standard.object(forKey: "ShowHUD") as? Bool ?? true {
            showCopiedHUD { NSApp.terminate(nil) }
        } else {
            quitSoon()
        }
    }
}

if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTest() ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
