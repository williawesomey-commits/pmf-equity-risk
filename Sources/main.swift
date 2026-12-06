// PMF Equity Risk: a Mac window onto the live "PMF Equity Risk" artifact.
//
// The app holds no data of its own. Every launch, every ⌘R and every return to the
// app after STALE_AFTER loads the artifact's current published version, so a
// republish reaches every installed copy without anyone downloading anything again.
//
// Test flags: --ephemeral uses a fresh, cookie-less web store (a teammate who has
// never signed in to Claude); --snapshot <file.png> saves what the window shows
// about 12 seconds after loading, then quits; --reload-once reloads after the first
// load, as ⌘R does, before the snapshot; --url <url> loads another address (to test
// the offline page); --capture <prefix> saves the whole window (splash and toast
// included) at a few moments, as <prefix>-<moment>.png.

import Cocoa
import WebKit

enum Config {
    static let artifactURL = URL(string: "https://claude.ai/artifact/DedtsJRrMie2LAjCo9oJBS")!
    static let dashboardURL: URL = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--url"), i + 1 < a.count, let u = URL(string: a[i + 1]) { return u }
        return artifactURL
    }()
    static let staleAfter: TimeInterval = 10 * 60
    static let appName = "PMF Equity Risk"
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var container: NSView!
    private var splash: SplashView?
    private let progress = ProgressLine(frame: NSRect(x: 0, y: 0, width: 100, height: 2.5))
    private let toast = Toast()
    private var freezeFrame: NSImageView?
    private var awaitingReady = false
    private var isRefresh = false
    private var readyWork: DispatchWorkItem?
    private var progressObservation: NSKeyValueObservation?
    private let capturePrefix: String? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--capture"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()
    private var lastLoaded: Date?
    private var showingErrorPage = false
    private var refreshTimer: Timer?

    private let snapshotPath: String? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--snapshot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()
    private let ephemeral = CommandLine.arguments.contains("--ephemeral")
    private var reloadOnce = CommandLine.arguments.contains("--reload-once")
    private var snapshotScheduled = false
    private func log(_ s: String) { if snapshotPath != nil { print(s); fflush(stdout) } }

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let config = WKWebViewConfiguration()
        config.websiteDataStore = ephemeral ? .nonPersistent() : .default()
        // The dashboard is drawn inside a frame on claudeusercontent.com. This tells the app
        // when that frame has finished loading, so the splash or the frozen picture of the
        // previous load can fade into the drawn page instead of a blank one.
        let ready = WKUserScript(source: """
            (function(){ if (!/claudeusercontent\\.com$/.test(location.hostname)) return;
              function send(){ try { window.webkit.messageHandlers.pmfReady.postMessage(1) } catch (e) {} }
              // Report only once the page has text and two frames have been painted.
              function painted(){ if (!document.body || !document.body.innerText.trim()) return setTimeout(painted, 100);
                requestAnimationFrame(function(){ requestAnimationFrame(send) }) }
              if (document.readyState === 'complete') painted(); else addEventListener('load', painted, { once: true });
            })();
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(ready)
        config.userContentController.add(self, name: "pmfReady")
        // Claude's artifact page has a top bar (title, Share, Sign in, notice) that is browser
        // chrome, not part of the dashboard. The page has its own switch to hide that bar and
        // give the dashboard the full window; this turns it on, and back on if the page resets
        // it. If a future version of the page drops the switch, the bar simply shows again.
        let chrome = WKUserScript(source: """
            (function(){ if (location.hostname !== 'claude.ai' || !location.pathname.startsWith('/artifact/')) return;
              var root = document.documentElement;
              function hide(){ if (!root.hasAttribute('data-header-hidden')) root.setAttribute('data-header-hidden', '') }
              hide();
              new MutationObserver(hide).observe(root, { attributes: true, attributeFilter: ['data-header-hidden'] });
            })();
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(chrome)
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 880), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.underPageBackgroundColor = Self.pageBackground
        let zoom = UserDefaults.standard.double(forKey: "pageZoom")
        webView.pageZoom = zoom > 0 ? zoom : 1

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 880),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = Config.appName
        window.backgroundColor = Self.pageBackground
        window.minSize = NSSize(width: 420, height: 480)
        window.tabbingMode = .disallowed

        container = NSView(frame: webView.frame)
        container.wantsLayer = true
        container.addSubview(webView)
        progress.frame = NSRect(x: 0, y: container.bounds.height - 2.5, width: container.bounds.width, height: 2.5)
        progress.autoresizingMask = [.width, .minYMargin]
        container.addSubview(progress)
        container.addSubview(toast)
        let splash = SplashView(frame: container.bounds)
        splash.autoresizingMask = [.width, .height]
        container.addSubview(splash)
        self.splash = splash
        window.contentView = container
        progressObservation = webView.observe(\.estimatedProgress) { [weak self] wv, _ in
            DispatchQueue.main.async { self?.progress.set(0.1 + wv.estimatedProgress * 0.75) }
        }
        window.center()
        window.setFrameAutosaveName("PMFEquityRiskMain")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        NotificationCenter.default.addObserver(self, selector: #selector(refreshIfStale),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshIfStale),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        // Picks up a republish while the window sits open in the background.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { [weak self] _ in
            guard let self, !NSApp.isActive else { return }
            self.refreshIfStale()
        }

        if snapshotPath != nil {
            // Fallback in case the page never reports that it finished loading.
            DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in self?.takeSnapshotAndQuit() }
        }
        if capturePrefix != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.capture("splash-early") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in self?.capture("splash-drawn") }
        }
        loadDashboard()
    }

    // MARK: Motion around loads

    /// Covers the page with a still picture of itself while a refresh loads, so it
    /// crossfades to the new numbers instead of flashing blank.
    private func freeze(then load: @escaping () -> Void) {
        guard splash == nil, freezeFrame == nil, !showingErrorPage, lastLoaded != nil else { return load() }
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self else { return }
            if let image {
                let still = NSImageView(frame: self.webView.frame)
                still.image = image
                still.imageScaling = .scaleAxesIndependently
                still.autoresizingMask = [.width, .height]
                self.container.addSubview(still, positioned: .above, relativeTo: self.webView)
                self.freezeFrame = still
            }
            load()
        }
    }

    private func thaw(animated: Bool = true) {
        guard let still = freezeFrame else { return }
        freezeFrame = nil
        guard animated else { return still.removeFromSuperview() }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0.15 : 0.4
            still.animator().alphaValue = 0
        }, completionHandler: { still.removeFromSuperview() })
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "pmfReady", awaitingReady else { return }
        // Frames can report one after another; wait for the last, then a beat for it to paint.
        scheduleReady(after: 0.35)
    }

    private func scheduleReady(after delay: TimeInterval) {
        readyWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dashboardReady() }
        readyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func dashboardReady() {
        guard awaitingReady else { return }
        awaitingReady = false
        log("dashboard ready (refresh=\(isRefresh))")
        if let s = splash { splash = nil; s.dismiss() }
        thaw()
        progress.finish()
        if isRefresh {
            let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
            toast.show("Up to date as of \(time)", in: container)
            if capturePrefix != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.capture("toast") }
            }
        } else if capturePrefix != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.capture("ready") }
        }
    }

    /// Saves the whole window, the app's own layers included (testing only).
    private func capture(_ moment: String) {
        guard let prefix = capturePrefix, let layer = container.layer else { return }
        let scale = window.backingScaleFactor
        let size = container.bounds.size
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        (layer.presentation() ?? layer).render(in: ctx)
        guard let image = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(prefix)-\(moment).png"))
        // The page itself is drawn out of process; WebKit's own snapshot shows what is really on it.
        webView.takeSnapshot(with: nil) { img, _ in
            if let tiff = img?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(prefix)-\(moment)-web.png"))
            }
        }
        print("captured \(moment)"); fflush(stdout)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: Loading

    @objc func loadDashboard() {
        isRefresh = lastLoaded != nil && splash == nil
        awaitingReady = true
        if isRefresh { progress.begin() }
        freeze { [weak self] in self?.startLoad() }
    }

    private func startLoad() {
        showingErrorPage = false
        window.subtitle = "Loading latest data…"
        // The numbers live in a frame inside the page, so a cache policy on the top-level
        // request is not enough. Empty every cache first (cookies and saved settings stay)
        // so each load fetches the version that is published now.
        let caches: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
                                   WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeServiceWorkerRegistrations]
        webView.configuration.websiteDataStore.removeData(ofTypes: caches, modifiedSince: .distantPast) { [weak self] in
            guard let self else { return }
            let request = URLRequest(url: Config.dashboardURL, cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 30)
            self.webView.load(request)
        }
    }

    @objc func refreshIfStale() {
        guard webView != nil, !webView.isLoading else { return }
        let stale = lastLoaded.map { Date().timeIntervalSince($0) > Config.staleAfter } ?? true
        if showingErrorPage || stale { loadDashboard() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        log("finished: \(webView.url?.absoluteString ?? "-") errorPage=\(showingErrorPage)")
        guard !showingErrorPage else { return }
        lastLoaded = Date()
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        window.subtitle = "Refreshed \(time)"
        // If the frame never reports in, don't leave the splash or the still picture up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.awaitingReady == true { self?.dashboardReady() }
        }
        if reloadOnce {
            reloadOnce = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.log("reloading, as ⌘R does")
                self?.loadDashboard()
            }
            return
        }
        if snapshotPath != nil, !snapshotScheduled {
            snapshotScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in self?.takeSnapshotAndQuit() }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: Error) {
        let e = error as NSError
        // A newer load replaced this one, or a link was handed to the browser.
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && e.code == 102 { return }
        log("load failed: \(e.domain) \(e.code) \(e.localizedDescription)")
        showingErrorPage = true
        awaitingReady = false
        readyWork?.cancel()
        if let s = splash { splash = nil; s.dismiss() }
        thaw(animated: false)
        progress.cancel()
        window.subtitle = "Offline"
        webView.loadHTMLString(Self.errorPage(e.localizedDescription), baseURL: nil)
        if snapshotPath != nil, !snapshotScheduled {
            snapshotScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.takeSnapshotAndQuit() }
        }
    }

    // MARK: Links and pop-ups

    /// Pages that belong inside the app: the dashboard, the frame it renders in, and
    /// Claude sign-in in case a link ever stops being public. Everything else opens
    /// in the default browser.
    private func belongsInApp(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host.hasSuffix(".claudeusercontent.com") { return true }
        if host == "claude.ai" {
            let p = url.path
            return p.hasPrefix(Config.artifactURL.path) || p.hasPrefix("/login") || p.hasPrefix("/magic-link")
                || p.hasPrefix("/api/") || p.hasPrefix("/cdn-cgi/") || p.hasPrefix("/oauth")
        }
        return host == "accounts.google.com" || host == "appleid.apple.com"
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else {
            return decisionHandler(.cancel)
        }
        // The dashboard itself runs in a sub-frame; let frames load what they need.
        if let frame = action.targetFrame, !frame.isMainFrame { return decisionHandler(.allow) }
        // "Try again" on the offline page goes through the normal load path.
        if showingErrorPage && action.navigationType == .linkActivated {
            loadDashboard()
            return decisionHandler(.cancel)
        }
        if ["about", "data", "blob"].contains(scheme) { return decisionHandler(.allow) }
        guard scheme == "http" || scheme == "https" else {
            NSWorkspace.shared.open(url)          // mailto: and the like
            return decisionHandler(.cancel)
        }
        if belongsInApp(url) || action.navigationType != .linkActivated { return decisionHandler(.allow) }
        NSWorkspace.shared.open(url)
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if let http = response.response as? HTTPURLResponse {
            log("response \(http.statusCode) \(response.isForMainFrame ? "main " : "frame") \(http.url?.host ?? "-")"
                + " cache-control=\(http.value(forHTTPHeaderField: "Cache-Control") ?? "none")")
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if belongsInApp(url) { webView.load(action.request) } else { NSWorkspace.shared.open(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    // MARK: Menu actions

    @objc func zoomIn() { setZoom(webView.pageZoom + 0.1) }
    @objc func zoomOut() { setZoom(webView.pageZoom - 0.1) }
    @objc func actualSize() { setZoom(1) }
    private func setZoom(_ z: CGFloat) {
        let clamped = min(2.0, max(0.5, (z * 10).rounded() / 10))
        webView.pageZoom = clamped
        UserDefaults.standard.set(Double(clamped), forKey: "pageZoom")
    }

    @objc func openInBrowser() { NSWorkspace.shared.open(Config.artifactURL) }

    private func buildMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(Config.appName)",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(Config.appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others",
                                         action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(Config.appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu: appMenu, title: Config.appName)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu: edit, title: "Edit")

        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Reload Latest Data", action: #selector(loadDashboard), keyEquivalent: "r").target = self
        let browser = view.addItem(withTitle: "Open in Browser", action: #selector(openInBrowser), keyEquivalent: "o")
        browser.keyEquivalentModifierMask = [.command, .shift]
        browser.target = self
        view.addItem(.separator())
        view.addItem(withTitle: "Actual Size", action: #selector(actualSize), keyEquivalent: "0").target = self
        view.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "=").target = self
        view.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-").target = self
        view.addItem(.separator())
        let full = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]
        main.addItem(submenu: view, title: "View")

        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        win.addItem(.separator())
        win.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        main.addItem(submenu: win, title: "Window")
        NSApp.windowsMenu = win

        NSApp.mainMenu = main
    }

    // MARK: Snapshot (testing only)

    private func takeSnapshotAndQuit() {
        guard let path = snapshotPath else { return }
        webView.takeSnapshot(with: nil) { image, error in
            if let image, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: path))
                print("snapshot: \(path)")
            } else {
                print("snapshot failed: \(error?.localizedDescription ?? "no image")")
            }
            print("url: \(self.webView.url?.absoluteString ?? "-")  title: \(self.webView.title ?? "-")")
            NSApp.terminate(nil)
        }
    }

    // MARK: Look

    static let pageBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x11 / 255, green: 0x15 / 255, blue: 0x1B / 255, alpha: 1)
            : NSColor(srgbRed: 0xF3 / 255, green: 0xF5 / 255, blue: 0xF8 / 255, alpha: 1)
    }

    static func errorPage(_ detail: String) -> String {
        let safe = detail.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        return """
        <!doctype html><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <style>
        body{margin:0;height:100vh;display:grid;place-items:center;font:15px -apple-system,sans-serif;
             background:#F3F5F8;color:#152130}
        @media (prefers-color-scheme:dark){body{background:#11151B;color:#E7EBF0}}
        div{max-width:420px;text-align:center;padding:24px}
        h1{font-size:20px;margin:0 0 8px} p{opacity:.7;margin:0 0 20px;line-height:1.45}
        a{display:inline-block;padding:8px 18px;border-radius:999px;background:#152130;color:#fff;text-decoration:none;font-weight:600}
        @media (prefers-color-scheme:dark){a{background:#E7EBF0;color:#11151B}}
        </style>
        <div><h1>Can't reach the risk dashboard</h1>
        <p>Check your internet connection. The app will try again when you come back to it.<br><small>\(safe)</small></p>
        <a href="\(Config.artifactURL.absoluteString)">Try again</a></div>
        """
    }
}

extension NSMenu {
    func addItem(submenu: NSMenu, title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        addItem(item)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
