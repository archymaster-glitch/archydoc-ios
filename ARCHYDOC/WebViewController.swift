import CoreNFC
import UIKit
import WebKit

/// ARCHYDOC pour iPhone : l'application web ARCHYDOC dans une WKWebView, avec un pont NFC
/// (webkit.messageHandlers.archyChip) accepté uniquement depuis l'origine officielle.
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {

    private var web: WKWebView!
    private let startURL = URL(string: Bundle.main.object(forInfoDictionaryKey: "ArchydocStartURL") as? String
                               ?? "https://archydoc.arche-globalsecurity.fr/")!
    private lazy var allowedHost = startURL.host ?? ""
    private let chip = ChipBridge()

    override func loadView() {
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .default()
        let ucc = WKUserContentController()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let info = "window.ARCHY_NATIVE={platform:'ios',nfc:\(NFCTagReaderSession.readingAvailable),version:'\(version)'};"
        ucc.addUserScript(WKUserScript(source: info, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.add(self, name: "archyChip")
        conf.userContentController = ucc
        conf.applicationNameForUserAgent = "ARCHYDOC-iOS/\(version)"
        web = WKWebView(frame: .zero, configuration: conf)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        view = web
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        web.load(URLRequest(url: startURL))
        chip.send = { [weak self] js in self?.evaluate(js) }
    }

    private func trusted(_ url: URL?) -> Bool {
        url?.scheme == "https" && url?.host == allowedHost
    }

    private func evaluate(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.trusted(self.web.url) else { return }
            self.web.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    // MARK: Pont JavaScript
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "archyChip", message.frameInfo.isMainFrame,
              trusted(message.frameInfo.request.url), let body = message.body as? String else { return }
        chip.read(json: body)
    }

    // MARK: Navigation : seule l'origine ARCHYDOC est chargée dans l'application
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if trusted(url) || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" {
            return decisionHandler(.allow)
        }
        if action.targetFrame?.isMainFrame ?? true { UIApplication.shared.open(url) }   // site ARCHE, e-mail
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }            // liens target=_blank
        return nil
    }
}
