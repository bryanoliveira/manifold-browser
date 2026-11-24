import Foundation

// Manifold: Google Scholar PDF Reader draws papers in WebKit.
//
// The reader (reader.html, an extension page framed in the PDF's tab) puts a
// loader frame inside it, and the loader asks the PDF's page for the file.
// The page's script answers only a frame with an opaque origin ("null"),
// which Chrome gives the loader through the manifest's `sandbox` entry.
// WebKit doesn't apply that entry, so three things are mended in the package:
//
// - The reader frames its loader with `allow-same-origin` taken out of the
//   frame's sandbox, so the loader's origin is opaque, as in Chrome.
// - WebKit doesn't run animation frames in that hidden cross-origin frame:
//   PDF.js read the paper and counted its pages, and every canvas waited for
//   a first drawing callback that never came, leaving the page blank. The
//   loader gets a 16 ms timer in their place.
// - PDF.js's worker can't start from a blob:null address in WebKit, so the
//   packaged worker script is loaded into the loader before PDF.js, which
//   then runs it in the frame.
//
// The package is recognised by those very files and words; anything else is
// left alone. Called by ExtensionShims.prepare; a change here needs
// ExtensionShims.preparation raised.
//
// Its blank pages after a pause had another cause, in WebKit's worker
// restarts: FramedWorkerKeepalive.swift.

enum ScholarReader {
    nonisolated static func prepare(_ manifest: [String: Any], in folder: URL, inside: (String, URL) -> URL?) {
        let sandbox = manifest["sandbox"] as? [String: Any]
        guard (sandbox?["pages"] as? [String])?.contains("pdf_loader_iframe.html") == true,
              let reader = inside("reader-compiled.js", folder),
              let loader = inside("pdf_loader_iframe.html", folder),
              let worker = inside("pdf.worker.min.js", folder),
              FileManager.default.fileExists(atPath: worker.path),
              var script = try? String(contentsOf: reader, encoding: .utf8),
              var html = try? String(contentsOf: loader, encoding: .utf8) else { return }
        let original = #".sandbox="allow-same-origin allow-scripts allow-downloads""#
        let isolated = #".sandbox="allow-scripts allow-downloads""#
        let loaderTag = #"<script src="/pdf_loader-compiled.js">"#
        let workerTag = #"<script src="/pdf.worker.min.js"></script>"#
        guard script.contains(original) || script.contains(isolated), html.contains(loaderTag) else { return }
        if script.contains(original) {
            script = script.replacingOccurrences(of: original, with: isolated)
            try? script.write(to: reader, atomically: true, encoding: .utf8)
        }
        let drawingClock = """
        window.requestAnimationFrame = callback => setTimeout(() => callback(performance.now()), 16);
        window.cancelAnimationFrame = handle => clearTimeout(handle);
        """
        if let renderer = inside("pdf_loader-compiled.js", folder),
           let source = try? String(contentsOf: renderer, encoding: .utf8),
           !source.contains(drawingClock) {
            try? (drawingClock + "\n" + source).write(to: renderer, atomically: true, encoding: .utf8)
        }
        if !html.contains(workerTag) {
            html = html.replacingOccurrences(of: loaderTag, with: workerTag + loaderTag)
            try? html.write(to: loader, atomically: true, encoding: .utf8)
        }
    }
}
