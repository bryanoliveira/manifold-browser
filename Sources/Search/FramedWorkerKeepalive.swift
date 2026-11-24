import Foundation

// Manifold: while an extension's own page is framed in a website's tab, its
// worker is kept from going idle.
//
// WebKit stops an extension's worker after half a minute idle and starts it
// again for the next event. If a page of that extension is then framed in a
// website's tab, the restart fails: WebKit runs such a frame in the website's
// process (see `embedded` in ExtensionShims.script), and the worker it starts
// again has no extension APIs. Its first line that uses `chrome` throws (or
// its import fails: ModuleWorkerShim.swift), the worker is dead, and so is
// upstream's revive while the frame stays open. Google Scholar PDF Reader
// frames its reader in every PDF's tab: half a minute after the last use,
// every PDF opened came up blank.
//
// So a framed page repeats, every 15 seconds, the word upstream's shim
// already has it say once as it starts ({__searchFramed: true}). Only the
// worker's shim answers it; the extension's listeners never see it. A
// message counts as activity, so the worker stays up while the frame is
// open, and goes idle as usual once the last such tab is closed or asleep.
//
// Appended to the shim by ExtensionShims.shim(for:). A change here needs
// ExtensionShims.preparation raised, so that packages are prepared again.

enum FramedWorkerKeepalive {
    nonisolated static let seconds = 15

    nonisolated static let script = """

    /* Manifold: FramedWorkerKeepalive.swift */
    (() => {
      try {
        const root = globalThis, chrome = root.chrome || root.browser;
        if (typeof window === "undefined" || window.top === window) return;
        if (!chrome || !chrome.runtime || !chrome.runtime.id) return;
        // The extension's own page, not a content script in the website's.
        if (location.origin !== new URL(chrome.runtime.getURL("/")).origin) return;
        let framed = false;
        try { const a = location.ancestorOrigins; framed = !!(a && a.length && [...a].some((o) => o !== location.origin)); } catch (e) {}
        if (!framed) { try { framed = window.top.location.origin !== location.origin; } catch (e) { framed = true; } }
        if (!framed) return;
        const send = Object.getPrototypeOf(chrome.runtime).sendMessage;
        setInterval(() => {
          try { Promise.resolve(send.call(chrome.runtime, { __searchFramed: true })).catch(() => {}); } catch (e) {}
        }, \(seconds * 1000));
      } catch (e) {}
    })();
    """
}
