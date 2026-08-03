#!/usr/bin/env swift
//
//  make-demo-gif.swift — builds docs/demo.gif for the README.
//
//  System frameworks only (WebKit renders the frames, ImageIO writes the GIF).
//  Nothing to install: `swift tools/make-demo-gif.swift`.
//
//  The command output below is real `agent-bell` output, with two deliberate
//  substitutions: home paths are shown as `~` and the per-project ring counts use
//  example names. The real table lists private repositories.
//
import AppKit
import WebKit
import UniformTypeIdentifiers

// ---------------------------------------------------------------- content ----

/// A step is a typed command plus the output it produces.
struct Step {
    let command: String
    let output: [String]
    /// Seconds to hold the finished frame before moving on.
    let hold: Double
}

let steps: [Step] = [
    Step(command: "agent-bell status", output: [
        "w|agent-bell: ON    (turn off: agent-bell off)",
        "d|  hook script : ~/bin/agent-bell-hook (executable)",
        "d|  sounds      : Notification → Ping.aiff   Stop → Glass.aiff   (volume 0.4)",
        "w|  ~/.claude/settings.json  Notification=yes  Stop=yes",
        "d|  log         : ~/.agent-bell.log  (on, 97 lines)",
        "d|  last 24h    : 96 rings",
        "d|      api-service          14",
        "d|      docs-site             9",
        "d|      my-app               12",
    ], hold: 2.0),
    Step(command: "agent-bell off", output: [
        "y|agent-bell: OFF — sounds muted (flag: ~/.agent-bell-off)",
    ], hold: 1.2),
    Step(command: "agent-bell status", output: [
        "y|agent-bell: OFF — muted by ~/.agent-bell-off   (turn on: agent-bell on)",
        "d|  hook script : ~/bin/agent-bell-hook (executable)",
        "d|  sounds      : Notification → Ping.aiff   Stop → Glass.aiff   (volume 0.4)",
        "w|  ~/.claude/settings.json  Notification=yes  Stop=yes",
    ], hold: 1.8),
    Step(command: "agent-bell on", output: [
        "g|agent-bell: ON  — sounds enabled",
    ], hold: 1.5),
]

let W = 1000, H = 486
let outURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("docs/demo.gif")

// ------------------------------------------------------------ frame build ----

/// One rendered frame: the HTML body of the terminal, and how long it shows.
struct Frame { let html: String; let delay: Double }

func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;")
     .replacingOccurrences(of: "<", with: "&lt;")
     .replacingOccurrences(of: ">", with: "&gt;")
}

/// "g|text" -> span coloured green. Bare text is treated as default-white.
func span(_ raw: String) -> String {
    let cls: String, body: String
    if raw.count > 1, raw.dropFirst().first == "|" {
        cls = String(raw.first!); body = String(raw.dropFirst(2))
    } else {
        cls = "w"; body = raw
    }
    // Echoed command lines keep the green prompt the live line uses.
    if cls == "p", body.hasPrefix("$ ") {
        return "<div class=\"l p\"><span class=\"pr\">$</span>\(esc(String(body.dropFirst(1))))</div>"
    }
    return "<div class=\"l \(cls)\">\(esc(body))</div>"
}

/// Lines that fit in the window body at the CSS font-size/line-height below.
let visibleLines = 15

func screen(history: [String], typed: String, caret: Bool) -> String {
    var live = "<div class=\"l p\"><span class=\"pr\">$</span> \(esc(typed))"
    live += caret ? "<span class=\"c\"></span>" : ""
    live += "</div>"
    // Scroll like a terminal: keep the tail, so the newest output is always on screen.
    let rendered = history.map(span) + [live]
    return rendered.suffix(visibleLines).joined()
}

var frames: [Frame] = []
var history: [String] = []

for step in steps {
    // type the command in chunks so the GIF stays small
    var shown = ""
    let chars = Array(step.command)
    var i = 0
    while i < chars.count {
        let n = min(3, chars.count - i)
        shown += String(chars[i..<(i + n)])
        i += n
        frames.append(Frame(html: screen(history: history, typed: shown, caret: true), delay: 0.09))
    }
    // brief pause on the completed command line
    frames.append(Frame(html: screen(history: history, typed: step.command, caret: true), delay: 0.35))
    // commit the command + its output to history, then hold
    history.append("p|$ \(step.command)")
    history.append(contentsOf: step.output)
    history.append("")
    frames.append(Frame(html: screen(history: history, typed: "", caret: true), delay: step.hold))
}

// ---------------------------------------------------------------- render ----

let css = """
<style>
  html,body { margin:0; padding:0; background:#010409; }
  .win { margin:20px; border:1px solid #30363d; border-radius:12px; overflow:hidden;
         background:#0d1117; font-family: ui-monospace, SFMono-Regular, 'SF Mono', Menlo, monospace; }
  .bar { height:34px; background:#161b22; display:flex; align-items:center; padding-left:14px; gap:8px; }
  .dot { width:11px; height:11px; border-radius:50%; }
  .body { padding:16px 20px 20px; font-size:16px; line-height:1.55; }
  .l { white-space:pre; min-height:1.55em; }
  .w { color:#e6edf3; } .d { color:#8b949e; } .g { color:#3fb950; }
  .y { color:#d29922; } .p { color:#e6edf3; }
  .pr { color:#3fb950; }
  .c { display:inline-block; width:9px; height:17px; background:#e6edf3;
       vertical-align:-3px; margin-left:2px; }
</style>
"""

let shell = """
<!doctype html><html><head><meta charset="utf-8">\(css)</head><body>
<div class="win">
  <div class="bar"><div class="dot" style="background:#ff5f57"></div>
    <div class="dot" style="background:#febc2e"></div>
    <div class="dot" style="background:#28c840"></div></div>
  <div class="body" id="s"></div>
</div></body></html>
"""

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class Renderer: NSObject, WKNavigationDelegate {
    let web: WKWebView
    var idx = 0
    var images: [CGImage] = []

    override init() {
        let cfg = WKWebViewConfiguration()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: W, height: H), configuration: cfg)
        super.init()
        web.navigationDelegate = self
    }

    func webView(_ wv: WKWebView, didFinish nav: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.next() }
    }

    func next() {
        guard idx < frames.count else { return finish() }
        let js = "document.getElementById('s').innerHTML = `\(frames[idx].html)`;"
        web.evaluateJavaScript(js) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { self.shoot() }
        }
    }

    func shoot() {
        let cfg = WKSnapshotConfiguration()
        cfg.rect = CGRect(x: 0, y: 0, width: W, height: H)
        cfg.snapshotWidth = NSNumber(value: W)
        web.takeSnapshot(with: cfg) { image, err in
            guard let image = image else {
                FileHandle.standardError.write("snapshot failed: \(err?.localizedDescription ?? "?")\n".data(using: .utf8)!)
                exit(1)
            }
            var r = CGRect(x: 0, y: 0, width: W, height: H)
            guard let cg = image.cgImage(forProposedRect: &r, context: nil, hints: nil) else { exit(1) }
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: r)
            guard let flat = ctx.makeImage() else { exit(1) }
            self.images.append(flat)
            self.idx += 1
            if self.idx % 5 == 0 { FileHandle.standardError.write(".".data(using: .utf8)!) }
            DispatchQueue.main.async { self.next() }
        }
    }

    func finish() {
        try? FileManager.default.createDirectory(
            at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(
            outURL as CFURL, UTType.gif.identifier as CFString, images.count, nil) else { exit(1) }
        CGImageDestinationSetProperties(dest, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        for (n, img) in images.enumerated() {
            CGImageDestinationAddImage(dest, img, [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: frames[n].delay,
                    kCGImagePropertyGIFUnclampedDelayTime: frames[n].delay,
                ]
            ] as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else { exit(1) }
        let total = frames.reduce(0.0) { $0 + $1.delay }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int) ?? 0
        print("\ndocs/demo.gif — \(images.count) frames, \(String(format: "%.1f", total))s, \(bytes / 1024) KB")
        exit(0)
    }
}

let renderer = Renderer()
renderer.web.loadHTMLString(shell, baseURL: nil)
app.run()
