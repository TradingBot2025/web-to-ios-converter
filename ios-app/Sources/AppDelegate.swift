import UIKit
import WebKit

// WebToiOS native app: a full-screen WKWebView that loads the URL in
// app-config.json (replaceable inside the .ipa before signing).
// The app is built UNSIGNED by GitHub Actions. Sign it on install with
// YOUR Apple ID via AltStore / SideStore / Sideloadly / Xcode (free,
// 7-day) or a paid Apple Developer certificate (1-year / TestFlight).
//
// FULL-SCREEN FIX: the web view is pinned to ALL FOUR edges of the
// root view (view.topAnchor / leading / trailing / bottomAnchor) --
// NOT to the safe-area guide. Pinning the top to the safe area (the
// old code) left the theme-colour background showing as a bar above
// the web page on every notch / Dynamic Island iPhone, so the site
// never got the device's real screen size. Edge-to-edge + the
// LaunchScreen storyboard in Info.plist makes iOS hand the web view
// the current device's exact full resolution (every iPhone/iPad
// size, portrait and landscape), with no letterboxing.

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

final class RootViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    let cfg: AppConfig
    var webView: WKWebView!
    var progress: UIProgressView!

    init(cfg: AppConfig) { self.cfg = cfg; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Only visible for an instant while the first page loads:
        // the web view itself now covers the whole screen.
        view.backgroundColor = colorFromHex(cfg.themeColor)
        title = cfg.name ?? "My App"

        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []
        conf.preferences.javaScriptCanOpenWindowsAutomatically = true

        webView = WKWebView(frame: .zero, configuration: conf)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        // Let the website use the ENTIRE screen height/width.
        // With an automatic inset adjustment iOS would shrink the
        // web viewport by the notch/status-bar safe area again.
        // Sites that need notch padding can use
        // env(safe-area-inset-top) themselves (viewport-fit=cover).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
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
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let cfg = loadAppConfig()
        window = UIWindow(frame: UIScreen.main.bounds)
        let root = RootViewController(cfg: cfg)
        window?.rootViewController = root
        window?.makeKeyAndVisible()
        return true
    }
}
