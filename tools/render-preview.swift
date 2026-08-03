#!/usr/bin/env swift
//
//  render-preview.swift — rasterises docs/preview.svg to docs/preview.png.
//
//  GitHub's social preview accepts PNG/JPG/GIF, not SVG, so the committed SVG
//  cannot be uploaded directly. WebKit does the render, so what you get is what a
//  browser shows. System frameworks only: `swift tools/render-preview.swift`.
//
//  Upload the result at Settings → General → Social preview.
//
import AppKit
import WebKit

let W = 1280, H = 640   // GitHub's recommended social-preview size
let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let input = cwd.appendingPathComponent("docs/preview.svg")
let output = cwd.appendingPathComponent("docs/preview.png")

guard FileManager.default.fileExists(atPath: input.path) else {
    FileHandle.standardError.write("no docs/preview.svg — run from the repo root\n".data(using: .utf8)!)
    exit(1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class Renderer: NSObject, WKNavigationDelegate {
    let web: WKWebView
    override init() {
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: W, height: H),
                        configuration: WKWebViewConfiguration())
        super.init()
        web.navigationDelegate = self
    }

    func webView(_ wv: WKWebView, didFinish nav: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.shoot() }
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
            // Redraw at exact pixel size so a Retina backing scale can't change it.
            guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: r)
            guard let flat = ctx.makeImage(),
                  let dest = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil)
            else { exit(1) }
            CGImageDestinationAddImage(dest, flat, nil)
            guard CGImageDestinationFinalize(dest) else { exit(1) }
            let bytes = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
            print("docs/preview.png — \(flat.width)x\(flat.height), \(bytes / 1024) KB")
            exit(0)
        }
    }
}

let renderer = Renderer()
renderer.web.loadFileURL(input, allowingReadAccessTo: input.deletingLastPathComponent())
app.run()
