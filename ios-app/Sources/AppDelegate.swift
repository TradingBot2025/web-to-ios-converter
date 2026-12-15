import UIKit
import WebKit
import UserNotifications

// WebToiOS native app: a full-screen WKWebView that loads the URL in
// app-config.json (replaceable inside the .ipa before signing).
// The app is built UNSIGNED by GitHub Actions. Sign it on install with
// YOUR Apple ID via AltStore / SideStore / Sideloadly / Xcode (free,
// 7-day) or a paid Apple Developer certificate (1-year / TestFlight).
//
// HONEST ARCHITECTURE (why notifications were missing):
// This is a native iOS SHELL whose only screen is a WKWebView --
// "the website inside an app". WKWebView has NO built-in Web Push
// (no window.Notification / service-worker push), so a site that
// relies on Web Push (e.g. a hotel request app) gets NO
// notifications inside this shell, and the browser may report
// notification/camera/mic access as blocked. This file now:
//  1) grants web camera/mic requests via the WKUIDelegate method
//     that was missing (Info.plist usage strings already existed),
//  2) asks iOS for native notification permission and registers
//     for remote notifications (APNs token printed to the console;
//     real server push additionally needs a SIGNED build with the
//     Push Notifications entitlement + an APNs key on the server),
//  3) injects a tiny Notification bridge so pages calling
//     Notification.requestPermission() / new Notification(...) get
//     a real native local notification instead of "blocked",
//  4) auto-insets scroll content for the safe area so page headers
//     are no longer hidden under the notch / Dynamic Island.
//
// FULL-SCREEN: the web view frame stays pinned to ALL FOUR edges
// (no letterbox bars, real device resolution), but
// contentInsetAdjustmentBehavior is now .automatic (was .never).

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
    return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

final class RootViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let cfg: AppConfig
    var webView: WKWebView!
    var progress: UIProgressView!

    init(cfg: AppConfig) { self.cfg = cfg; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = colorFromHex(cfg.themeColor)
        title = cfg.name ?? "My App"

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
        (function(){if(!window.webkit||!window.webkit.messageHandlers||!window.webkit.messageHandlers.wtNotify){return}window.WebToiOSNative={request:function(){window.webkit.messageHandlers.wtNotify.postMessage({action:'request'})},show:function(t,b){window.webkit.messageHandlers.wtNotify.postMessage({action:'show',title:String(t||''),body:String(b||'')})}};window.__wtNotifyPermission=function(p){window.__wtPermission=p;if(window.__wtPermResolve){var r=window.__wtPermResolve;window.__wtPermResolve=null;try{r(p)}catch(e){}}};if(typeof window.Notification==='undefined'){function N(t,o){o=o||{};window.WebToiOSNative.show(t,o.body||'')}N.requestPermission=function(cb){var pr=new Promise(function(res){if(window.__wtPermission){res(window.__wtPermission);return}window.__wtPermResolve=res;window.WebToiOSNative.request();setTimeout(function(){if(window.__wtPermResolve){var r=window.__wtPermResolve;window.__wtPermResolve=null;r(window.__wtPermission||'denied')}},5000)});if(cb){pr.then(function(v){try{cb(v)}catch(e){}})}return pr};Object.defineProperty(N,'permission',{get:function(){return window.__wtPermission||'default'}});window.Notification=N}})();
        """
        conf.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        webView = WKWebView(frame: .zero, configuration: conf)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        // Frame stays edge-to-edge, but scrollable content is now
        // auto-inset for the safe area (notch / Dynamic Island /
        // status bar / home indicator) instead of .never.
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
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
                    self?.webView.evaluateJavaScript("window.__wtNotifyPermission && window.__wtNotifyPermission('\(p)')")
                }
            }
        } else if action == "show" {
            let content = UNMutableNotificationContent()
            content.title = body["title"] as? String ?? "Notification"
            content.body = body["body"] as? String ?? ""
            content.sound = .default
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req)
        }
    }

    // FIX for "access is blocked": without this WKUIDelegate method
    // WKWebView denies every camera/microphone request from the
    // page, even though Info.plist already declares the usage
    // descriptions. Granting makes the iOS system prompt appear.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKMediaCapturePermissionsDecision) -> Void) {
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
