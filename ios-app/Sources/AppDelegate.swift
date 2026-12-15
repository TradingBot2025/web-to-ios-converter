import UIKit
import WebKit
import UserNotifications

// WebToiOS native app: a full-screen WKWebView that loads the URL in
// app-config.json (replaceable inside the .ipa before signing).
// The app is built UNSIGNED by GitHub Actions. Sign it on install with
// YOUR Apple ID via AltStore / SideStore / Sideloadly / Xcode (free,
// 7-day) or a paid Apple Developer certificate (1-year / TestFlight).
//
// HONEST ARCHITECTURE (why notifications were missing / access blocked):
// This is a native iOS SHELL whose only screen is a WKWebView --
// "the website inside an app", NOT a fully native app. WKWebView has
// NO built-in Web Push (no service-worker push, and on most iOS
// versions no window.Notification), so a site that relies on Web Push
// (e.g. a hotel request app) gets NO server push inside this shell,
// and the page may report notification/camera/mic as blocked.
// This file now:
//  1) grants web camera/mic via WKUIDelegate
//     requestMediaCapturePermissionFor (the method that was missing;
//     Info.plist usage strings already existed). NOTE: getUserMedia
//     also needs a SECURE context -- an http:// site is blocked by
//     the web layer before this delegate runs, so use https://.
//  2) asks iOS for native notification permission and registers for
//     remote notifications (APNs token printed to the console; real
//     server push additionally needs a SIGNED build with the Push
//     Notifications entitlement + an APNs key on the server -- an
//     unsigned/sideloaded shell cannot receive APNs push).
//  3) injects a tiny Notification bridge so pages calling
//     Notification.requestPermission() / new Notification(...) get
//     a real native LOCAL notification instead of "blocked".
//     Local only: this does not make server Web Push (VAPID) work.
//     For real web push on iPhone use Safari > Add to Home Screen
//     for the installed PWA (iOS 16.4+), not this WKWebView wrapper.
//  4) runs TRULY edge-to-edge (see FULL-SCREEN below) so the page
//     fills the whole screen like a native app, with no shell bars.
//
// FULL-SCREEN (fix for "not full screen, looks like a shell"):
// The web view frame is pinned to ALL FOUR edges of the window
// (no letterbox bars, real device resolution) AND:
//  - contentInsetAdjustmentBehavior is .never with zero insets, so
//    iOS does NOT push/inset the web content for the safe area.
//    (Was .automatic: that inset the page below the status bar /
//    notch and left theme-coloured bars top+bottom = "shell" look.
//    Pages that need notch spacing should use CSS env(safe-area-inset-*)
//    themselves, now possible because we force viewport-fit=cover.)
//  - status bar is hidden and the home indicator auto-hides
//    (prefersStatusBarHidden / prefersHomeIndicatorAutoHidden,
//    with UIViewControllerBasedStatusBarAppearance in Info.plist).
//  - web view is transparent (not opaque theme colour), so bounce /
//    overscroll shows the page background, never a coloured bar.
//  - an injected script forces viewport-fit=cover (width=device-width,
//    initial-scale=1) when the site forgot it, so 100vh / fixed
//    layouts use the full device screen incl. under the notch.

struct AppConfig: Decodable {
    let name: String?
    let url: String?
    let bundleId: String?
    let themeColor: String?
}

func loadAppConfig() -> AppConfig {
    if let u = Bundle.main.url(forResource: "app-config", withExtension: "json"),
       let d = try? Data(contentsOf: u),
       let c = try? JSONDecoder().decode(AppConfig.self, from: d) {
        return c
    }
    return AppConfig(name: "My App", url: "https://example.com", bundleId: "com.myapp.app", themeColor: "#0b7a6e")
}

func colorFromHex(_ hex: String?) -> UIColor {
    var h = (hex ?? "#0b7a6e").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
    guard h.count == 6, let v = UInt32(h, radix: 16) else { return UIColor(red: 0.04, green: 0.48, blue: 0.43, alpha: 1) }
    return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat(v & 0xFF >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

final class RootViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let cfg: AppConfig
    var webView: WKWebView!
    var progress: UIProgressView!

    init(cfg: AppConfig) { self.cfg = cfg; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // True full-screen chrome: no status bar, home indicator fades away.
    override var prefersStatusBarHidden: Bool { true }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var childForHomeIndicatorAutoHidden: UIViewController? { self }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = colorFromHex(cfg.themeColor)
        title = cfg.name ?? "My App"
        setNeedsStatusBarAppearanceUpdate()

        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []
        conf.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Notification bridge: WKWebView exposes no Notification API,
        // so sites see permission "blocked"/undefined. This injected
        // script (only fills the gap when Notification is undefined)
        // forwards requestPermission()/new Notification() to native.
        conf.userContentController.add(self, name: "wtNotify")
        let bridge = """
        (function(){var h=window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.wtNotify;if(!h)return;window.WebToiOSNative={request:function(){h.postMessage({action:'request'})},show:function(t,b){h.postMessage({action:'show',title:String(t||''),body:String(b||'')})}};window.__wtNotifyPermission=function(p){window.__wtPermission=p;if(window.__wtResolve){var r=window.__wtResolve;window.__wtResolve=null;r(p)}};if(typeof window.Notification==='undefined'){function N(t,o){o=o||{};window.WebToiOSNative.show(t,o.body||'')}N.requestPermission=function(cb){var pr=new Promise(function(res){window.__wtResolve=res;window.WebToiOSNative.request()});if(cb)pr.then(function(v){cb(v)});return pr};Object.defineProperty(N,'permission',{get:function(){return window.__wtPermission||'default'}});window.Notification=N}})();
        """
        conf.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        // Full-screen viewport fix: many sites ship a viewport without
        // viewport-fit=cover, so WKWebView lays them out in the old
        // (smaller) area and they look letterboxed / shelled. Force
        // cover so the page can use the entire device screen.
        let viewportFix = "(function(){function f(){var m=document.querySelector('meta[name=\"viewport\"]');if(!m){m=document.createElement('meta');m.name='viewport';(document.head||document.documentElement).appendChild(m)}var c=m.getAttribute('content')||'';if(c.indexOf('viewport-fit')<0){m.setAttribute('content',(c?c+',':'')+'width=device-width,initial-scale=1,viewport-fit=cover')}}if(document.head)f();else document.addEventListener('DOMContentLoaded',f)})();"
        conf.userContentController.addUserScript(WKUserScript(source: viewportFix, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        webView = WKWebView(frame: .zero, configuration: conf)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        // TRUE edge-to-edge: no safe-area insetting, no indicator
        // insets, transparent background (no theme-colour shell bars).
        webView.backgroundColor = .clear
        webView.isOpaque = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.contentInset = .zero
        webView.scrollView.scrollIndicatorInsets = .zero
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        view.addSubview(webView)

        progress = UIProgressView(progressViewStyle: .default)
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.tintColor = .white
        view.addSubview(progress)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            progress.topAnchor.constraint(equalTo: view.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2)
        ])
        webView.addObserver(self, forKeyPath: #keyPath(WKWebView.estimatedProgress), options: .new, context: nil)

        let target = cfg.url ?? "https://example.com"
        if let u = URL(string: target) {
            webView.load(URLRequest(url: u))
        }
    }

    deinit {
        if let wv = webView {
            wv.removeObserver(self, forKeyPath: #keyPath(WKWebView.estimatedProgress))
        }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        if keyPath == "estimatedProgress", let wv = webView {
            progress.progress = Float(wv.estimatedProgress)
            progress.isHidden = wv.estimatedProgress >= 1.0
        }
    }

    // Native notification bridge handler (see injected script).
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "wtNotify", let body = message.body as? [String: Any] else { return }
        let action = body["action"] as? String ?? ""
        if action == "request" {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
                let p = granted ? "granted" : "denied"
                DispatchQueue.main.async {
                    self?.webView.evaluateJavaScript("window.__wtNotifyPermission && window.__wtNotifyPermission('" + p + "')")
                }
            }
        } else if action == "show" {
            let content = UNMutableNotificationContent()
            content.title = body["title"] as? String ?? "Notification"
            content.body = body["body"] as? String ?? ""
            content.sound = .default
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
        }
    }

    // FIX for "access is blocked": without this WKUIDelegate method
    // WKWebView denies every camera/microphone request from the page,
    // even though Info.plist already declares the usage descriptions.
    // Granting makes the iOS system prompt appear. (Correct iOS 17+
    // / Xcode 16 name; the old decideMediaCapturePermissionsFor name
    // does not exist in the current SDK.)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    // Open external links (tel:, mailto:, App Store) outside the web view.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = navigationAction.request.url, u.scheme != "http", u.scheme != "https", !u.absoluteString.hasPrefix("about:") {
            UIApplication.shared.open(u)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // Allow web pages to open new windows inside this web view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            webView.load(URLRequest(url: u))
        }
        return nil
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Native notifications: become the notification-center
        // delegate, ask permission, and (if granted) register for
        // remote push. On unsigned/sideloaded builds APNs
        // registration will fail gracefully (see callback below) --
        // local notifications via the bridge still work, and real
        // server push needs a signed build with the Push
        // Notifications entitlement + an APNs key on the server.
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            if granted {
                DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
            }
        }
        let cfg = loadAppConfig()
        window = UIWindow(frame: UIScreen.main.bounds)
        let root = RootViewController(cfg: cfg)
        window?.rootViewController = root
        window?.makeKeyAndVisible()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        print("[WebToiOS] APNs device token: \(token)")
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[WebToiOS] Remote push registration failed (needs signed Push entitlement + APNs key): \(error.localizedDescription)")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
