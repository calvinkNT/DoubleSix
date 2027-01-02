// DoubleSix.app: a guided installer around doublesix.sh. The script does all the work. This turns what it prints into stages and
// progress bars, and its questions into check boxes. What the script itself says is under Show Details.
import AppKit
import IOKit

// MARK: what the script prints

/// Cuts the script's output into lines without colour codes. `live` is the last line, which has no end yet: a question or a progress count.
struct Output {
    private var rest: [UInt8] = []
    var live: String { Output.clean(rest) }
    mutating func feed(_ data: [UInt8]) -> [String] {
        rest += data; var lines: [String] = [], from = 0
        for i in rest.indices where rest[i] == 10 { lines.append(Output.clean(Array(rest[from..<i]))); from = i + 1 }
        if let r = rest[from...].dropLast().lastIndex(of: 13) { from = r + 1 }   // a count that was written over: kept, it would make every update slower than the last
        rest.removeFirst(from); return lines
    }
    private static func clean(_ b: [UInt8]) -> String {
        var s = String(decoding: b, as: UTF8.self).replacingOccurrences(of: "\u{1B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression)
        while s.unicodeScalars.last == "\r" { s.unicodeScalars.removeLast() }
        if let r = s.unicodeScalars.lastIndex(of: "\r") { s = String(s.unicodeScalars[s.unicodeScalars.index(after: r)...]) }   // progress writes over its own line
        for (a, b) in [("Run ./doublesix.sh and choose", "Choose step"), ("Control-C to stop", "press Stop"), ("./doublesix.sh", "DoubleSix")] { s = s.replacingOccurrences(of: a, with: b) }
        return s
    }
}
func match(_ s: String, _ pattern: String) -> [String]? {
    guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
    return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
}
/// "writing root.tar" as "Writing root.tar". File names, and names like iBSS and iOS, stay as they are.
func capital(_ s: String) -> String { match(s, "^[a-z]+ ") == nil ? s : s.prefix(1).uppercased() + s.dropFirst() }
let menuQuestion = "^Start at which step\\?.*= ?(\\d)"

let stages = ["Download", "Build iOS 6", "Safety check", "Install", "Start iOS 6", "Siri, push and GPS"]
/// How far the whole install is when the script gets here: what the line, heading or file name begins with, its step, and percent.
/// shortcut: percentages from one install on an M-series Mac, with 5 minutes for the downloads; another Mac or internet line moves unevenly
let marks: [(String, Int, Double)] = [
    ("Downloading Apple firmware", 1, 0), ("ios6_rootfs.dmg.enc", 1, 0), ("ios10_iBSS.im4p", 1, 10), ("ios10_rootfs.dmg", 1, 10),
    ("Decrypting Apple", 2, 34), ("decrypting ios6_rootfs.dmg", 2, 34), ("Rebuilding", 2, 36), ("copying ios6_rootfs.dmg", 2, 36), ("applying overlay.tar", 2, 38), ("Packing", 2, 41), ("packing root.tar", 2, 41), ("data.tar owners", 2, 43), ("Building boot chain", 2, 45),
    ("Safety check", 3, 46), ("Saving files", 3, 47),
    ("Creating iOS 12.4", 4, 48), ("Booting the SSH ramdisk", 4, 49), ("Saving the modem", 4, 52), ("Writing new partitions", 4, 53), ("Writing iOS 6", 4, 56), ("writing root.tar", 4, 56), ("writing data.tar", 4, 87), ("root entries", 4, 90),
    ("Tethered boot", 5, 93), ("Setting up Siri", 6, 96), ("Setting up GPS", 6, 97), ("ios12_BuildManifest.plist", 6, 97), ("ios12_modem.bbfw", 6, 97), ("Copying the modem software", 6, 98),
]
/// What the window says once a line or heading that begins like this was printed: what runs from then on. "" is the line itself.
/// Whatever is not here, or a count in `counter`, is only in the log.
let says: [(String, String)] = [
    ("Checking tools", "Checking gaster, img4, irecovery and sshpass"), ("Fetching Cydia", "Downloading Cydia and its packages"), ("Fetching ", "Downloading the SSH ramdisk tools"),
    ("Downloading Apple firmware", "Connecting to Apple"), ("Decrypting Apple", "Reading ios6_rootfs.dmg.enc"),
    ("Rebuilding", "Creating a disk image"), ("overlay applied", "Making the linen pictures"),
    ("Packing root.tar", "Packing root.tar"), ("root.tar owners", "Packing data.tar"), ("data.tar owners", "Checking root.tar + data.tar"),
    ("The boot files are missing", "Making the boot files"), ("Building boot chain", "Patching iBSS, iBEC, DeviceTree and kernelcache"),
    ("Safety check", "Checking pairing and activation"), ("Saving files", "Reading FairPlay, activation and modem files"),
    ("[*] Getting device info", "Exploit (gaster)"), ("usb_timeout", "Decrypting iBSS and iBEC"), ("main: Starting", "Patching iBSS and iBEC"), ("Starting KPlooshFinder", "Patching kernelcache"), ("rdsk", "Adding SSH to the ramdisk"),
    ("Ramdisk ready", "Reading the partitions"), ("The ramdisk has to start again", "Restarting the phone"), ("The ramdisk did not come up", ""),
    ("Saving the modem", "Reading FairPlay, activation and modem files"), ("Not everything could be read", "Looking for files from an earlier install"),
    ("Writing new partitions", "Writing the GPT"), ("Writing iOS 6", "Formatting the partitions (newfs_hfs)"),
    ("writing root.tar", "Writing root.tar"), ("writing data.tar", "Writing data.tar"), ("root entries", "Checking the file system (fsck_hfs)"),
    ("iOS 6 is written", "Restarting the phone"), ("An error occurred, trying again", ""), ("The phone is not back on USB yet", ""),
    ("Setting up Siri", "Connecting to the phone"), ("Waiting for the phone", ""), ("Siri is set up", "Setting up push notifications"), ("Siri: will not work", "Setting up push notifications"),
    ("Setting up GPS", "Connecting to Apple"), ("Asking Apple to sign", ""), ("Copying the modem software", ""), ("Apple signed the modem software", "Starting the modem"),
    ("Deleting the downloads", ""), ("GPS: set up", "Removing OpenSSH from the phone"), ("GPS is already set up", "Removing OpenSSH from the phone"),
]
func spoken(_ l: String) -> String? { l.hasSuffix("; trying again") ? "Connection lost, trying again" : says.first { l.hasPrefix($0.0) }.map { $0.1.isEmpty ? l : $0.1 } }
/// A count of our own tools, as the window says it.
func counter(_ n: String) -> String? { match(n, "^ios\\d+_\\S+$") != nil ? "Downloading \(n)" : marks.contains { n.hasPrefix($0.0) } ? capital(n) : nil }
/// What is downloaded to make the ramdisk, in order.
let fetched = ["BuildManifest", "iBSS", "iBEC", "DeviceTree", ".trustcache", "kernelcache", ".dmg"]
/// What goes to a phone in DFU mode, in order.
let parts = ["exploit", "iBSS", "iBEC", "logo", "ramdisk", "device tree", "trust cache", "kernel"]

/// A question of the script as a page. `yes` is sent once the boxes are ticked.
struct Ask {
    var starts: String, title: String, text: String, boxes: [String] = [], yes = "", next = "Next", cancel = "Cancel", back = "\u{3}"   // Control-C
    var recent = false   // recent: also show what the script said just before
}
let asks = [
    Ask(starts: "Type 'I OWN THIS'", title: "Safety check", text: "Find My iPhone can't be checked from this Mac. If it is on, you will be locked out of the phone after the erase. Turn it off in Settings first.",
        boxes: ["This iPhone is mine", "Find My iPhone is turned off"], yes: "I OWN THIS"),
    Ask(starts: "Type 'ERASE'", title: "Erase iPhone", text: "iOS 6 replaces everything on the phone. Photos, messages and apps that aren't backed up are gone for good.",
        boxes: ["I understand that everything on this iPhone will be erased"], yes: "ERASE", next: "Erase iPhone", back: "\n"),
    Ask(starts: "Type 'NO BACKUP'", title: "Some of this iPhone's files couldn't be saved", text: "Nothing is erased yet. After the erase, only a full restore with Finder or iTunes brings the missing files back.",
        boxes: ["Erase it without these files"], yes: "NO BACKUP", next: "Erase Anyway", back: "\n"),
    Ask(starts: "Press return to go on, or", title: "Push notifications", text: "", next: "Continue Anyway", recent: true),
    Ask(starts: "When iOS 6 has started", title: "iOS 6 is starting", text: "Wait until the phone shows its lock screen, then press Next. Siri, push notifications and GPS are set up next.",
        cancel: "Later", back: "no\n"),
    Ask(starts: "Press return when it is installed", title: "Install OpenSSH on the phone", text: "Join a Wi-Fi network, open Cydia, search for OpenSSH and install it. Then press Next.", cancel: "Later", back: "later\n"),
]

if CommandLine.arguments.contains("--check") {   // build.sh runs this
    var o = Output()
    precondition(o.feed(Array("\u{1B}[1m==> Hel".utf8)) == [] && o.feed(Array("lo\u{1B}[0m\r\nA: 1 of 9 MB\rA: 2 of 9 MB".utf8)) == ["==> Hello"] && o.live == "A: 2 of 9 MB")
    precondition(o.feed([13, 10]) == ["A: 2 of 9 MB"] && o.live == "")
    precondition(o.feed(Array("\rB: 1 of 9 MB\rB: 2 of 9 MB\r".utf8)) == [] && o.live == "B: 2 of 9 MB" && o.feed([10]) == ["B: 2 of 9 MB"])
    let e = Array("é".utf8); precondition(o.feed([e[0]]) == [] && o.feed([e[1], 10]) == ["é"])
    precondition(o.feed(Array("die. Run ./doublesix.sh and choose 2\n".utf8)) == ["die. Choose step 2"])
    precondition(match("Start at which step? Return = 5, q = stop: ", menuQuestion)?[1] == "5" && match("  3) Safety check", "^ +(\\d)\\) (.+)$")?[2] == "Safety check" && match("x", menuQuestion) == nil)
    precondition(Progress("Writing iOS 6: 5 of 20 MB")?.part == 0.25 && Progress("Packing: 500 of 1000")?.detail == "50%" && Progress("[=====     ]  45.3%")?.detail == "45%")
    precondition(Progress("ios10_iBSS.im4p: 0 of 0 MB") == nil && Progress("root entries 5 (tar 5)") == nil && Progress("ios6_rootfs.dmg.enc: 1 of 2 MB")?.name == "ios6_rootfs.dmg.enc")
    precondition(Progress(" 40% [====>      ]").map { $0.fetch && $0.part == 0.4 } == true && Progress("[=====     ]  45.3%")?.fetch == false)
    for l in ["root.tar owners: 0:0=47234, 0:80=7466", "  disk0s1: LBA 6..7812494 (32.000 GB) APFS 'Container'", "GPT state: stock", "tools ok", "none", "0x8193e0 0xa8 0x20", "Version: 9bfd - 38"] { precondition(!(spoken(l) ?? "").contains(l), l) }
    precondition(spoken("  disk0s1: LBA 6") == nil && spoken("none") == nil && counter("main: Applying") == nil && counter("ios10_rootfs.dmg") == "Downloading ios10_rootfs.dmg" && counter("writing root.tar") == "Writing root.tar")
    precondition(capital("writing root.tar") == "Writing root.tar" && capital("ios10_rootfs.dmg") == "ios10_rootfs.dmg" && capital("iOS 6 is written") == "iOS 6 is written")
    precondition(stopStep("No built image. Choose step 2", 4, 4) == ("No built image.", 2) && stopStep("", 0, 5) == ("", 0) && stopStep("x", 1, 3) == ("x", 3) && stopStep("", 1, 5) == ("", 0))
    precondition(zip(marks, marks.dropFirst()).allSatisfy { $0.1 <= $1.1 && $0.2 <= $1.2 })
    // every question the script can ask has a page, every heading a place on the overall bar, and every mark a line that prints it
    let script = try! String(contentsOfFile: Bundle.main.resourcePath! + "/doublesix.sh", encoding: .utf8)
    func all(_ p: String) -> [String] { script.components(separatedBy: "\n").flatMap { l in try! NSRegularExpression(pattern: p).matches(in: l, range: NSRange(l.startIndex..., in: l)).map { String(l[Range($0.range(at: 1), in: l)!]) } } }
    let questions = all("read -r -p \"([^\"]+)\"").filter { !$0.hasPrefix("Start at which step?") }
    precondition(questions.count == asks.count, "\(questions.count) questions in doublesix.sh, \(asks.count) pages")
    for q in questions { precondition(asks.contains { q.hasPrefix($0.starts) }, "no page for: " + q) }
    let known = marks.map { $0.0 } + ["Checking tools", "Please put the iPhone in DFU", "Fetching the SSH-ramdisk", "Reading the system", "Making release/"]   // the last three never come up in the app
    for s in all("say \"([^\"]+)\"") { precondition(known.contains { s.hasPrefix($0) }, "no mark for: " + s) }
    let source = script + ["overlay", "vfdecrypt", "build_flash_image", "n61", "own"].map { try! String(contentsOfFile: Bundle.main.resourcePath! + "/tools/\($0).py", encoding: .utf8) }.joined()
    for m in marks { precondition(source.contains(m.0), "nothing prints: " + m.0) }
    for s in says where !["[*] Getting", "usb_timeout", "main: Starting", "Starting KPlooshFinder", "rdsk"].contains(where: { s.0.hasPrefix($0) }) { precondition(source.contains(s.0), "nothing prints: " + s.0) }   // those are SSHRD_Script's
    for p in parts { precondition(script.contains("send \"\(p)\"") || script.contains("-> \(p)"), "nothing sends: " + p) }
    print("app check ok"); exit(0)
}

/// Why it stopped and the step to go on from: the one the script names at the end, or else the one it was at. 0 is Just Boot.
func stopStep(_ problem: String, _ first: Int, _ stage: Int) -> (String, Int) {
    if let m = match(problem, "^(.*?) ?Choose step (\\d)$") { return (m[1], first == 0 ? 0 : Int(m[2])!) }
    return (problem, first == 0 || stage == 5 ? 0 : max(stage, 1))   // starting iOS 6 again is Just Boot
}

/// "name: 3 of 9 MB" from our tools, "] 45.3%" from irecovery, which sends files to a phone in DFU mode, or "45% [" from pzb, which downloads the ramdisk (fetch).
struct Progress {
    var name = "", part = 0.0, detail = "", fetch = false
    init?(_ l: String) {
        if let m = match(l, "^(.+): (\\d+) of (\\d+)( MB)?$"), let a = Double(m[2]), let b = Double(m[3]), b > 0 {
            name = m[1]; part = min(a / b, 1); detail = m[4].isEmpty ? "\(Int(part * 100))%" : "\(m[2]) of \(m[3]) MB"
        } else if let m = match(l, "\\] +(\\d+\\.\\d)%$"), let a = Double(m[1]) { part = min(a / 100, 1); detail = "\(Int(a))%"
        } else if let m = match(l, "^ *(\\d+)% \\["), let a = Double(m[1]) { part = min(a / 100, 1); detail = "\(Int(a))%"; fetch = true } else { return nil }
    }
}

// MARK: the window

/// An iPhone 6 with the buttons to hold in blue.
final class Phone: NSView {
    var hold = (power: false, home: false) { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 64, height: 120) }
    override func draw(_ r: NSRect) {
        NSAffineTransform(transform: AffineTransform(scale: 0.7)).concat()   // drawn as 92 x 172
        func fill(_ r: NSRect, _ c: NSColor, _ radius: CGFloat) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
        let off = NSColor.tertiaryLabelColor, on = NSColor.controlAccentColor
        fill(NSRect(x: 84, y: 116, width: 6, height: 24), hold.power ? on : off, 2)
        off.setStroke(); let body = NSBezierPath(roundedRect: NSRect(x: 3, y: 3, width: 80, height: 166), xRadius: 14, yRadius: 14); body.lineWidth = 2; body.stroke()
        fill(NSRect(x: 9, y: 32, width: 68, height: 112), .quaternaryLabelColor, 2); fill(NSRect(x: 33, y: 154, width: 20, height: 3), off, 1.5)
        fill(NSRect(x: 33, y: 8, width: 20, height: 20), hold.home ? on : off, 10)
    }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    enum State { case looking, menu, running, ended }
    var state = State.looking
    var first = 0, stage = 0   // the step that was chosen, and the one it is at (1 to 6)
    var started: Bool { state == .running || state == .ended && first >= 0 }   // from Install on nothing starts again by itself
    var saved: [String: Bool] = [:]   // Siri, Push, GPS: whether their files were saved, once the script has said so
    var erased = false, retry = false   // the phone has no iOS any more; the last try to boot it failed
    var quitting = false, stopped = false   // stopped: by the user
    var task: Process?, input: FileHandle?, output = Output(), afterDevice = false, problem = "", heading = "", sending = "", recent: [String] = [], results: [String] = []
    var liveStart = 0, awake: NSObjectProtocol?, question: Timer?, again: Timer?, dfuTimer: Timer?, waitingForDFU = false
    var sliding = false, coming: [UInt8] = []   // the bar has no end to show; output that is not read yet
    var timed = (name: "", from: 0.0, at: Date())
    var mark = 0.0, at = 0.0, from = 0.0, to = 100.0   // percent of a whole install: the last mark, how far it is, and the part that was chosen
    var chosen = 1, can: Set<Int> = []   // the step to go on from, and the ones that make sense now
    var onNext: () -> Void = {}, onCancel: () -> Void = {}

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 320), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let title = NSTextField(wrappingLabelWithString: ""), text = NSTextField(wrappingLabelWithString: ""), op = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: ""), step = NSTextField(labelWithString: ""), percent = NSTextField(labelWithString: "")
    let bar = NSProgressIndicator(), total = NSProgressIndicator(), now = NSStackView(), overall = NSStackView(), phone = Phone(), steps = NSPopUpButton(), field = NSTextField(), boxes = NSStackView(), log = NSTextView(), scroll = NSScrollView()
    let next = NSButton(title: "Next", target: nil, action: nil), cancel = NSButton(title: "Cancel", target: nil, action: nil), more = NSButton(title: "Show Log", target: nil, action: nil), look = NSButton(title: "Try Again", target: nil, action: nil)

    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGPIPE, SIG_IGN); menus(); layout(); watchUSB(); launch(); NSApp.activate(ignoringOtherApps: true)
    }
    func layout() {
        title.font = .systemFont(ofSize: 15, weight: .semibold); text.font = .systemFont(ofSize: 13)
        for l in [op, step, detail, percent] { l.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular) }
        for l in [detail, percent] { l.textColor = .secondaryLabelColor; l.setContentHuggingPriority(.required, for: .horizontal); l.setContentCompressionResistancePriority(.required, for: .horizontal) }
        for l in [op, step] { l.lineBreakMode = .byTruncatingTail; l.setContentCompressionResistancePriority(.init(200), for: .horizontal) }
        for b in [bar, total] { b.style = .bar; b.wantsLayer = true }; total.isIndeterminate = false; total.layer?.speed = 1000
        bar.setAccessibilityLabel("Current operation"); total.setAccessibilityLabel("Overall"); steps.setAccessibilityLabel("Continue from Step"); log.setAccessibilityLabel("Log"); field.setAccessibilityLabel("Answer")
        steps.pullsDown = true
        for (b, a) in [(next, #selector(pressNext)), (cancel, #selector(pressCancel)), (more, #selector(pressMore)), (look, #selector(pressNext))] { b.target = self; b.action = a; b.bezelStyle = .rounded }
        next.keyEquivalent = "\r"; look.keyEquivalent = "\r"; cancel.keyEquivalent = "\u{1B}"
        scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder; scroll.documentView = log; scroll.isHidden = true
        log.isEditable = false; log.isRichText = false; log.autoresizingMask = .width; log.textContainerInset = NSSize(width: 6, height: 6)
        boxes.orientation = .vertical; boxes.alignment = .leading; boxes.spacing = 8
        let words = NSStackView(views: [title, text, boxes, field]); words.orientation = .vertical; words.alignment = .leading; words.spacing = 10
        let top = NSStackView(views: [phone, words]); top.alignment = .top; top.distribution = .fill; top.spacing = 20; phone.setContentHuggingPriority(.required, for: .horizontal)
        for (s, l, r, b) in [(now, op, detail, bar), (overall, step, percent, total)] {
            let line = NSStackView(views: [l, r]); line.distribution = .fill; s.addArrangedSubview(line); s.addArrangedSubview(b); s.orientation = .vertical; s.alignment = .leading; s.spacing = 4
            for v in [line, b] { v.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }
        }
        let page = NSStackView(views: [top, now, overall]); page.orientation = .vertical; page.alignment = .leading; page.spacing = 16
        let buttons = NSStackView(views: [steps, cancel, next]); buttons.spacing = 10
        let root = NSView(); window.contentView = root
        for v in [page, scroll, more, look, buttons] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        let fill = scroll.topAnchor.constraint(equalTo: page.bottomAnchor, constant: 14); fill.priority = .init(200); page.setHuggingPriority(.defaultHigh, for: .vertical)   // the log gets the space the page leaves
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: root.topAnchor, constant: 20), page.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20), page.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(greaterThanOrEqualTo: page.bottomAnchor, constant: 14), scroll.leadingAnchor.constraint(equalTo: page.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -16), fill,
            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20), buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20), next.widthAnchor.constraint(greaterThanOrEqualToConstant: 90),
            cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            more.leadingAnchor.constraint(equalTo: page.leadingAnchor), more.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            look.leadingAnchor.constraint(equalTo: page.leadingAnchor), look.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20), look.widthAnchor.constraint(greaterThanOrEqualToConstant: 90),
        ] + [top, now, overall].map { $0.widthAnchor.constraint(equalTo: page.widthAnchor) } + [title, text, field].map { $0.widthAnchor.constraint(equalTo: words.widthAnchor) })
        for v in [title, text] { v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        window.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "DoubleSix"; window.delegate = self; window.contentMinSize = NSSize(width: 520, height: 320); window.center(); window.makeKeyAndOrderFront(nil)
    }
    func menus() {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) { let i = NSMenuItem(), m = NSMenu(title: title); for x in items { m.addItem(withTitle: x.0, action: x.1, keyEquivalent: x.2) }; i.submenu = m; bar.addItem(i) }
        add("DoubleSix", [("About DoubleSix", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), ("Delete Boot Files…", #selector(deleteBoot), ""), ("Hide DoubleSix", #selector(NSApplication.hide(_:)), "h"), ("Quit DoubleSix", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Help", [("DoubleSix Instructions", #selector(help), "?")])
        NSApp.mainMenu = bar
    }
    @objc func help() { NSWorkspace.shared.open(URL(string: "https://github.com/calvinkNT/DoubleSix#readme")!) }


    /// Where run.sh or dummy.sh keeps the image and the boot files.
    lazy var images = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == "DoubleSix Dummy"
        ? URL(fileURLWithPath: NSTemporaryDirectory() + "doublesix-dummy-\(getpid())/w/image") : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("DoubleSix/work/image")
    static func boot(_ dir: URL) -> [URL] { ["iBSS", "iBEC", "DeviceTree", "kernelcache"].map { dir.appendingPathComponent($0 + ".img4") }.filter { FileManager.default.fileExists(atPath: $0.path) } }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action != #selector(deleteBoot) || state != .running && !App.boot(images).isEmpty }
    func deleteAlert() -> NSAlert {
        let a = NSAlert(); a.messageText = "Delete the boot files?"
        a.informativeText = "Just Boot needs them to start iOS 6 after every power-off. Without them, it downloads about 13 MB from Apple and makes them again."
            + (FileManager.default.fileExists(atPath: images.appendingPathComponent("root.tar").path) ? "\n\nThe built image can't be installed without them either: step 2 has to run again first." : "")
        a.addButton(withTitle: "Cancel"); a.addButton(withTitle: "Delete").hasDestructiveAction = true; return a
    }
    @objc func deleteBoot() { if deleteAlert().runModal() == .alertSecondButtonReturn, state != .running { removeBoot() } }
    func removeBoot() {
        do { for f in App.boot(images) { try FileManager.default.removeItem(at: f) } } catch { NSAlert(error: error).runModal() }
        if !started { launch() }   // the steps to choose from may be others now
    }

    // MARK: pages

    /// Every page is made here. What it does not name is hidden.
    func page(_ t: String, _ s: String, boxes names: [String] = [], next n: String? = nil, cancel c: String? = nil) {
        dfuTimer?.invalidate(); waitingForDFU = false
        title.stringValue = t; text.stringValue = s; text.isHidden = s.isEmpty; overall.isHidden = state != .running || first == 0   // Just Boot is one step
        for v in [phone, steps, field, now, look] as [NSView] { v.isHidden = true }
        boxes.views.forEach { $0.removeFromSuperview() }; boxes.isHidden = names.isEmpty
        for b in names { let x = NSButton(checkboxWithTitle: b, target: self, action: #selector(tick)); boxes.addArrangedSubview(x) }
        next.title = n ?? ""; next.isHidden = n == nil; next.isEnabled = true; cancel.title = c ?? ""; cancel.isHidden = c == nil; more.isHidden = false
    }
    /// A phone that nothing can be done with now: what to do first, and at most one button.
    func dead(_ s: String, look again: Bool) {
        if !scroll.isHidden { pressMore() }
        page("Welcome to DoubleSix", s); more.isHidden = true; look.isHidden = !again; onNext = launch
    }
    func showBar(_ part: Double?, _ name: String, _ more: String = "") {
        now.isHidden = false; op.stringValue = capital(name); op.toolTip = op.stringValue; detail.stringValue = more
        bar.layer?.speed = part == nil ? 1 : 1000   // macOS slides to a new value for half a second, and starts over at every count: the bar would never catch up
        if let p = part { if bar.isIndeterminate { bar.stopAnimation(nil); bar.isIndeterminate = false }; bar.doubleValue = p * 100
        } else if !bar.isIndeterminate || !sliding { bar.isIndeterminate = true; bar.startAnimation(nil) }   // starting it again would hold it at its first picture
        sliding = part == nil
    }
    /// Moves the overall bar to `part` of the way from the last mark to the next one. It never goes back.
    func move(_ line: String = "", _ part: Double = 0) {
        if let m = marks.first(where: { line.hasPrefix($0.0) }) { mark = max(mark, m.2); if first != 0 { stage = max(stage, m.1) } }
        at = min(to, max(at, mark + part * ((marks.first { $0.2 > mark }?.2 ?? 100) - mark)))
        total.doubleValue = (at - from) / (to - from) * 100; percent.stringValue = "\(Int(total.doubleValue))%"
        step.stringValue = "Overall: step \(stage) of 6, \(stages[stage - 1])"
    }
    func working() {
        page(heading.hasSuffix(":") ? String(heading.dropLast()) : heading, "", cancel: "Stop")
        onCancel = { if self.reallyStop() { self.send("\u{3}") } }; showBar(nil, spoken(heading) ?? "")
    }
    func progress(_ l: String) {
        if l.hasPrefix("-> ") { sending = String(l.dropFirst(3)); showBar(nil, sending == "exploit" ? "exploit (gaster)" : "sending \(sending)"); move("", Double(parts.firstIndex(of: sending) ?? 0) / Double(parts.count)); return }
        if l.hasPrefix("getting: ") { sending = l.components(separatedBy: "/").last!.replacingOccurrences(of: "getting: ", with: ""); showBar(nil, "Downloading \(sending)"); return }
        guard let p = Progress(l) else { return }
        if p.fetch {
            if p.part == 1 { return }   // pzb also says 100% before it begins
            move("", (Double(fetched.firstIndex { sending.contains($0) } ?? 0) + p.part) / Double(fetched.count + 1)); showBar(p.part, "Downloading \(sending)", p.detail); return
        }
        if p.name.isEmpty {
            move("", (Double(parts.firstIndex(of: sending) ?? 0) + p.part) / Double(parts.count))
            let then = ["iBSS": "Waiting for iBSS to start", "iBEC": "Waiting for iBEC to start", "kernel": heading.hasPrefix("Tethered") ? "Starting iOS 6" : "Starting the ramdisk"]
            if p.part == 1, let s = then[sending] { showBar(nil, s) } else { showBar(p.part, "Sending \(sending)", p.detail) }
            return
        }
        guard let name = counter(p.name) else { return }
        move(p.name, p.part)
        if p.part == 1 { showBar(nil, name.replacingOccurrences(of: "Downloading", with: "Checking")); return }   // all of it was read, but the next thing has not begun
        if timed.name != name || p.part < timed.from { timed = (name, p.part, Date()) }
        let gone = Date().timeIntervalSince(timed.at), moved = p.part - timed.from; var left = ""
        if gone > 5, moved > 0.01 { let m = Int((gone / moved * (1 - p.part) / 60).rounded(.up)); left = m > 1 ? ", about \(m) minutes left" : ", about a minute left" }
        showBar(p.part, name, p.detail + left)
    }
    func ask(_ l: String) {
        guard let a = asks.first(where: { l.hasPrefix($0.starts) }) else {   // a question this app does not know: type the answer
            page("DoubleSix asks", String(l.dropLast(2)), next: "Next", cancel: "Cancel"); field.stringValue = ""; field.isHidden = false; window.makeFirstResponder(field)
            onNext = { self.answer(self.field.stringValue + "\n") }; onCancel = { self.answer("\u{3}") }; return
        }
        var words = a.recent ? recent.suffix(3).joined(separator: "\n\n") : a.text
        func files(_ n: String, _ name: String) -> String { saved[n].map { name + ($0 ? ": saved" : ": NOT saved, will not work on iOS 6") + "\n" } ?? "" }
        if a.yes == "ERASE", !erased { words += "\n\n" + files("Push", "Push notifications") + "Siri and GPS: saved right after you press Erase iPhone. If that fails, you are asked again before anything is erased." }
        if a.yes == "NO BACKUP" { words = files("Siri", "Siri") + files("GPS", "GPS") + "\n" + words }
        page(a.title, words, boxes: a.boxes, next: a.next, cancel: a.cancel)
        onNext = { self.answer(a.yes + "\n") }; onCancel = { self.answer(a.back) }; tick()
    }
    var allTicked: Bool { boxes.views.allSatisfy { ($0 as! NSButton).state == .on } }
    @objc func tick() { next.isEnabled = allTicked }
    func answer(_ s: String) { recent = []; working(); send(s) }

    @objc func pressNext() { onNext() }
    @objc func pressCancel() { onCancel() }
    @objc func pressMore() {
        let open = scroll.isHidden; scroll.isHidden = !open; more.title = open ? "Hide Log" : "Show Log"
        var f = window.frame; let h: CGFloat = open ? 220 : -min(220, f.height - 348); f.size.height += h; f.origin.y -= h
        window.contentMinSize.height = open ? 540 : 320; window.setFrame(f, display: true, animate: true); log.scrollToEndOfDocument(nil)
    }

    // MARK: running the script

    func launch() {   // looks at the phone and stops at the script's menu
        input?.closeFile(); question?.invalidate(); again?.invalidate()   // a script that still waits at its menu ends when its input does
        output = Output(); coming = []; afterDevice = false; log.string = ""; liveStart = 0; steps.removeAllItems(); steps.addItem(withTitle: "Continue from Step"); device = ""; why = ""; problem = ""; stopped = false; saved = [:]; can = []; erased = false; retry = false; heading = ""; results = []; recent = []
        first = -1; stage = 0; state = .looking; page("DoubleSix", ""); showBar(nil, "Looking for an iPhone")
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/script")   // gives doublesix.sh a terminal, so that it asks its questions
        p.arguments = ["-q", "/dev/null", "/bin/bash", Bundle.main.resourcePath! + "/run.sh"]
        p.standardInput = i; p.standardOutput = o; p.standardError = o; task = p; input = i.fileHandleForWriting
        o.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; p.waitUntilExit() }
            DispatchQueue.main.async { if self.task === p { self.came([UInt8](d), p) } }
        }
        do { try p.run() } catch { problem = error.localizedDescription; ended(1) }
    }
    var device = "", why = ""
    func send(_ s: String) { if s == "\u{3}" { stopped = true }; try? input?.write(contentsOf: Data(s.utf8)) }

    /// Ten times a second is enough: a tool that counts thousands of times would keep the window behind.
    func came(_ d: [UInt8], _ p: Process) {
        func read() { let c = coming; coming = []; if !c.isEmpty { take(c) } }
        if d.isEmpty { read(); ended(p.terminationStatus); return }
        if coming.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if self.task === p { read() } } }
        coming += d
    }
    func take(_ data: [UInt8]) {
        log.textStorage!.beginEditing()
        for l in output.feed(data) { show(l, end: true); line(l) }
        show(output.live, end: false); log.textStorage!.endEditing(); log.scrollToEndOfDocument(nil); question?.invalidate(); if state == .running, !waitingForDFU, !output.live.isEmpty { progress(output.live) }
        question = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { _ in self.waiting(self.output.live) }   // nothing more came: is it a question?
    }
    func show(_ l: String, end: Bool) {
        let bold = l.hasPrefix("==> "), color: NSColor = l.hasPrefix("error: ") ? .systemRed : .textColor, t = log.textStorage!
        t.replaceCharacters(in: NSRange(location: liveStart, length: t.length - liveStart), with: NSAttributedString(string: l + (end ? "\n" : ""), attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: bold ? .bold : .regular), .foregroundColor: color]))
        if end, Progress(l)?.fetch != true { liveStart = t.length }   // pzb puts every count on a line of its own: the next one replaces it
    }
    func line(_ l: String) {
        if l.hasPrefix("error: "), problem.isEmpty { problem = capital(String(l.dropFirst(7))) }   // the first one is the reason
        if state != .running {
            if afterDevice, !l.isEmpty { why += (why.isEmpty ? "" : "\n") + l }
            if l.hasPrefix("Device: ") { device = String(l.dropFirst(8)); afterDevice = true }
            if let m = match(l, "^ +([0-6])\\) (.+)$") { can.insert(Int(m[1])!); if Int(m[1])! < 2 { return }; let i = NSMenuItem(title: "\(m[1])) \(m[2])", action: #selector(choose), keyEquivalent: ""); i.target = self; i.tag = Int(m[1])!; steps.menu?.addItem(i) }
            return
        }
        if l.isEmpty { return }
        if l.contains("put the iPhone in DFU mode") { stage = max(stage, first == 0 ? 5 : 4); move(); showDFU(); return }
        if l.hasPrefix("iOS 6 is written") { stage = 5 }
        if l == "GPT state: clean" || l == "==> Writing new partitions" { erased = true }
        if l.contains("did not come up") || l.hasPrefix("An error occurred") { retry = true }
        if l.hasPrefix("==> ") {
            heading = String(l.dropFirst(4)); recent = []; if heading.contains("(try ") { retry = false }; move(heading); working(); return
        }
        if waitingForDFU { working() }
        if asks.contains(where: { l.hasPrefix($0.starts) }) { return }   // a question that has been answered
        if let m = match(l, "^  (Siri|Push|GPS) \\(.+\\) +(NOT )?saved$") { saved[m[1]] = m[2].isEmpty }
        if l.hasPrefix("Push notifications: NOT saved") { saved["Push"] = false }
        recent.append(l); if stage == 6, match(l, "^(Siri|Push|GPS)( is|:)|^OpenSSH could") != nil { results.append(l.replacingOccurrences(of: " \\((details in|see) [^)]*\\)", with: "", options: .regularExpression)) }
        if l.hasPrefix("-> ") || l.hasPrefix("getting: ") || Progress(l) != nil { progress(l) } else { move(l); if let s = spoken(l) { showBar(nil, s) } }
    }
    func waiting(_ l: String) {
        if state == .looking, let m = match(l, menuQuestion) { chosen = Int(m[1])!; log.string = ""; liveStart = 0; ready() }
        else if state == .running, l.hasSuffix(": ") { ask(l); callUser() }
    }
    func ready() {
        state = .menu; let list = can.filter { $0 > 1 }, one = !can.contains(1) && list.count == 1   // one step only: a button instead of a list
        page("Welcome to DoubleSix", "Device: \(device)\n\(why)" + (chosen > 1 ? "\n\nTo go on, continue from step \(chosen)." : ""),
             next: can.contains(1) ? "Install" : chosen == 0 ? "Just Boot" : "Continue from Step \(chosen)", cancel: chosen == 0 && one ? "Continue from Step \(list.first!)" : nil)
        steps.isHidden = list.isEmpty || one
        onNext = { self.start(self.can.contains(1) ? 1 : self.chosen) }; onCancel = { self.start(list.first!) }
    }
    @objc func choose(_ i: NSMenuItem) { start(i.tag) }
    func ended(_ code: Int32) {
        task = nil; input = nil; if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        if quitting { NSApp.reply(toApplicationShouldTerminate: true); return }
        let ran = state == .running; state = .ended
        if !ran, device.isEmpty { page("Something went wrong", problem.isEmpty ? "Show Log has the reason." : problem, next: "Try Again")
        } else if !ran { dead("Device: \(device)\n" + (problem.isEmpty ? why : problem), look: !why.hasPrefix("iOS 6 is running"))   // nothing left to do with that phone
        } else if code != 0 { stoppedPage()
        } else if stage == 6 {
            let again = results.contains { $0.contains("could not be set up") }
            page(again ? "Not everything is set up" : "All done", (results + (again ? ["To try again, continue from step 6."] : [])).joined(separator: "\n\n"), next: again ? "Main Menu" : "Done")
        } else { page("Boot sent", first == 0 ? "" : "Siri, push and GPS are not set up yet. To do that, continue from step 6.", next: "Done") }
        onNext = launch; if ran { callUser() }
    }
    /// It stopped, by itself or by the user: why, what the phone is like now, and the step to start again from.
    func stoppedPage() {
        let (reason, n) = stopStep(problem, first, stage), byUser = stopped || reason.hasPrefix("Stopped")
        var words = byUser ? [] : [reason.isEmpty ? "“\(stages[max(stage, 1) - 1])” did not finish. Show Log has the reason." : reason + (reason.hasSuffix(".") ? "" : ".")]
        if byUser && reason.isEmpty || (n == 0 ? 5 : n) == stage && !reason.lowercased().contains("erased") {   // an error that names another step also says what the phone is like
            words.append(["", "What is already downloaded is kept.", "Nothing was changed on the phone.", "Nothing was changed on the phone.",
                          erased ? "The phone is erased, and iOS 6 is not completely on it yet." : "Nothing was erased this time. If the phone starts iOS 12, jailbreak it again first.",
                          first == 0 ? "iOS 6 is not running." : "iOS 6 is written, but it is not running. When it runs, continue from step 6 for Siri, push and GPS.", "iOS 6 works, but Siri, push and GPS are not completely set up."][max(stage, 1)])
        } else if byUser { words.append(reason.replacingOccurrences(of: "Stopped, n", with: "N")) }
        words.append(n == 0 ? "To start again, press Just Boot." : n == 1 ? "To start again, press Install (step 1)." : "To start again, continue from step \(n).")
        page(byUser ? "Stopped" : "Something went wrong", words.joined(separator: "\n\n"), next: "Main Menu")
    }
    func callUser() { if !NSApp.isActive { NSApp.requestUserAttention(.criticalRequest) } }

    func start(_ n: Int) {
        first = n; stage = n == 0 ? 5 : n; from = marks.first { $0.1 == stage }!.2; to = n == 0 ? marks.first { $0.1 == 6 }!.2 : 100; mark = from; at = from
        output = Output(); state = .running; heading = "Checking tools"; move(); working()
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Installing iOS 6")
        send("\(n)\n")
    }
    func reallyStop() -> Bool {
        let a = NSAlert(); a.messageText = "Stop DoubleSix?"; a.informativeText = "If it is writing to the phone, the phone will not start until you run that step again."
        a.addButton(withTitle: "Keep Going"); a.addButton(withTitle: "Stop"); return a.runModal() == .alertSecondButtonReturn
    }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        guard state == .running else { return .terminateNow }
        guard reallyStop() else { return .terminateCancel }
        guard state == .running else { return .terminateNow }
        quitting = true; send("\u{3}")   // it lets go of its disk images first
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func windowShouldClose(_ w: NSWindow) -> Bool { NSApp.terminate(nil); return false }

    // MARK: DFU mode

    /// The three things to do, with the one to do now in bold.
    func dfuSteps(_ now: Int) {
        let all = NSMutableAttributedString(), gap = NSMutableParagraphStyle(); gap.paragraphSpacing = 8
        for (i, s) in ["Press Start Countdown", "Hold Power and Home", "Let go of Power, but keep holding Home"].enumerated() {
            all.append(NSAttributedString(string: "\(i + 1). \(s)" + (i < 2 ? "\n" : ""), attributes: [.font: NSFont.systemFont(ofSize: 13, weight: i + 1 == now ? .semibold : .regular), .foregroundColor: i + 1 == now ? NSColor.labelColor : .tertiaryLabelColor, .paragraphStyle: gap]))
        }
        text.attributedStringValue = all; text.isHidden = false
    }
    func dfuPage(_ t: String, next n: String) {
        page(t, "", next: n, cancel: "Stop"); waitingForDFU = true; overall.isHidden = stage == 5   // starting iOS 6 is short: only the countdown
        onCancel = { if self.reallyStop() { self.send("\u{3}") } }
    }
    func showDFU() {
        dfuPage(retry ? "That try did not work. Put the iPhone in DFU mode again" : "Put the iPhone in DFU mode", next: "Start Countdown")
        phone.isHidden = false; phone.hold = (false, false); dfuSteps(1); onNext = countdown; callUser()
    }
    func countdown() {
        let phases = [("Get ready to hold Power and Home", 3, false, false), ("Hold Power and Home", 10, true, true), ("Let go of Power, keep holding Home", 5, false, true)]; var i = 0, left = phases[0].1; next.isEnabled = false
        func tell() { let p = phases[i]; title.stringValue = p.0; dfuSteps(max(i, 1) + 1); phone.hold = (p.2, p.3); showBar(1 - Double(left) / Double(p.1), "DFU countdown", left == 1 ? "1 second" : "\(left) seconds") }
        tell(); dfuTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            left -= 1; if left == 0 { i += 1; if i < phases.count { left = phases[i].1 } }
            if i < phases.count { tell() } else { t.invalidate(); self.searching() }
        }
    }
    func searching() {   // the script goes on by itself as soon as it sees the phone
        dfuPage("Searching for DFU iPhone...", next: "Try Again"); next.isHidden = true; showBar(nil, "")
        onNext = { self.showDFU(); self.countdown() }
        dfuTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in
            self.title.stringValue = "No iPhone in DFU mode found"; self.next.isHidden = false; self.text.isHidden = false
            self.text.stringValue = "The phone's screen has to be black. If the phone starts up, or stays black and nothing happens here, press Try Again."
        }
    }

    // MARK: plugging in

    func watchUSB() {
        guard let port = IONotificationPortCreate(0) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .commonModes)
        let me = Unmanaged.passUnretained(self).toOpaque(); var it: io_iterator_t = 0
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] where IOServiceAddMatchingNotification(port, kind, IOServiceMatching("IOUSBHostDevice"), { me, it in App.drain(it); Unmanaged<App>.fromOpaque(me!).takeUnretainedValue().usbChanged() }, me, &it) == 0 { App.drain(it) }   // reading the list once arms it
    }
    static func drain(_ it: io_iterator_t) { while case let o = IOIteratorNext(it), o != 0 { IOObjectRelease(o) } }
    func usbChanged() { again?.invalidate(); again = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in if !self.started { self.launch() } } }
}

let app = App(); NSApplication.shared.setActivationPolicy(.regular); NSApp.delegate = app; NSApp.run()
