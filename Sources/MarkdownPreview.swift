import AppKit
import CMarkGFM
import SwiftUI
import WebKit

enum GFM {
    private static let registerExtensions: Void = cmark_gfm_core_extensions_ensure_registered()
    private static let options = CMARK_OPT_VALIDATE_UTF8 | CMARK_OPT_FOOTNOTES

    static func html(_ source: String, includeRawHTML: Bool = false, decorateCode: Bool = false,
                     omitLeadingTitle: Bool = false) -> String {
        _ = registerExtensions
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tagfilter", "tasklist"] {
            cmark_parser_attach_syntax_extension(parser, cmark_find_syntax_extension(name))
        }

        func parse(_ text: String) -> OpaquePointer? {
            text.withCString { cmark_parser_feed(parser, $0, text.utf8.count) }
            return cmark_parser_finish(parser)
        }

        guard var document = parse(source) else { return "" }
        defer { cmark_node_free(document) }

        // Legacy Noty checkboxes still render as GFM tasks. Code fences and
        // indented code can contain literal checkbox characters.
        if source.contains(Tasks.open) || source.contains(Tasks.done) {
            let converted = convertLegacyTasks(source, document: document)
            if converted != source, let replacement = parse(converted) {
                cmark_node_free(document)
                document = replacement
            }
        }
        if omitLeadingTitle { removeLeadingTitle(in: document, source: source) }
        if decorateCode { decorateCodeBlocks(in: document) }

        let renderOptions = includeRawHTML ? options | CMARK_OPT_UNSAFE : options
        guard let result = cmark_render_html(document, renderOptions, cmark_parser_get_syntax_extensions(parser))
        else { return "" }
        defer { free(result) }
        return String(cString: result)
    }

    /// The hover card already shows the derived title above the body. Work on
    /// parsed nodes so a title never breaks a list, table, code block or reference.
    private static func removeLeadingTitle(in document: OpaquePointer, source: String) {
        guard let first = cmark_node_first_child(document),
              let titleLine = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                  .firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
              cmark_node_get_start_line(first) == titleLine + 1 else { return }
        let kind = cmark_node_get_type(first)
        guard kind == CMARK_NODE_HEADING || kind == CMARK_NODE_PARAGRAPH else { return }
        var prefix: [OpaquePointer] = []
        var child = cmark_node_first_child(first)
        while let node = child {
            let type = cmark_node_get_type(node)
            if type == CMARK_NODE_IMAGE { return }
            prefix.append(node)
            if type == CMARK_NODE_SOFTBREAK || type == CMARK_NODE_LINEBREAK {
                for part in prefix { cmark_node_free(part) }
                return
            }
            child = cmark_node_next(node)
        }
        if kind == CMARK_NODE_HEADING || cmark_node_get_start_line(first) == cmark_node_get_end_line(first) {
            cmark_node_free(first)
        }
    }

    private static func decorateCodeBlocks(in document: OpaquePointer) {
        guard let iterator = cmark_iter_new(document) else { return }
        var codeNodes: [OpaquePointer] = []
        while cmark_iter_next(iterator) != CMARK_EVENT_DONE {
            if let node = cmark_iter_get_node(iterator), cmark_node_get_type(node) == CMARK_NODE_CODE_BLOCK {
                codeNodes.append(node)
            }
        }
        cmark_iter_free(iterator)
        for node in codeNodes {
            guard let literal = cmark_node_get_literal(node),
                  let custom = cmark_node_new(CMARK_NODE_CUSTOM_BLOCK) else { continue }
            let language = cmark_node_get_fence_info(node).map { String(cString: $0) }
                .flatMap { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) }?.lowercased() ?? ""
            let html = codePanel(String(cString: literal), language: language)
            if cmark_node_set_on_enter(custom, html) != 0, cmark_node_insert_before(node, custom) != 0 {
                cmark_node_free(node)
            } else {
                cmark_node_free(custom)
            }
        }
    }

    private static func codePanel(_ code: String, language: String) -> String {
        let label = escape(language.isEmpty ? "TEXT" : language.uppercased())
        let header = "<div class=\"noty-code-label\">\(label)</div>"
        if language == "csv", let table = CSVTable(code) {
            let columns = table.columnCount
            let rows = table.rows.enumerated().map { index, row in
                let cell = index == 0 ? "th" : "td"
                let cells = (0..<columns).map { column in
                    let value = row.indices.contains(column) ? row[column] : ""
                    return "<\(cell)>\(escape(value))</\(cell)>"
                }.joined()
                return "<tr>\(cells)</tr>"
            }.joined()
            return "<div class=\"noty-code-panel\">\(header)<table class=\"noty-csv\">\(rows)</table></div>"
        }
        let text = code as NSString
        var codeHTML = ""
        var cursor = 0
        if let grammar = CodeHighlighter.grammar(for: language) {
            for token in CodeHighlighter.tokens(in: text, range: NSRange(location: 0, length: text.length),
                                                grammar: grammar) {
                codeHTML += escape(text.substring(with: NSRange(location: cursor, length: token.range.location - cursor)))
                codeHTML += "<span class=\"syntax-\(token.kind)\">\(escape(text.substring(with: token.range)))</span>"
                cursor = token.range.upperBound
            }
        }
        codeHTML += escape(text.substring(from: cursor))
        return "<div class=\"noty-code-panel\">\(header)<pre><code>\(codeHTML)</code></pre></div>"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func convertLegacyTasks(_ source: String, document: OpaquePointer) -> String {
        let text = source as NSString
        let converted = NSMutableString(string: source)
        guard let iterator = cmark_iter_new(document) else { return source }
        defer { cmark_iter_free(iterator) }
        var literalLines = IndexSet()
        while cmark_iter_next(iterator) != CMARK_EVENT_DONE {
            guard let node = cmark_iter_get_node(iterator) else { continue }
            let kind = cmark_node_get_type(node)
            if kind == CMARK_NODE_CODE_BLOCK || kind == CMARK_NODE_HTML_BLOCK {
                let start = Int(cmark_node_get_start_line(node))
                let end = Int(cmark_node_get_end_line(node))
                if start > 0, start <= end { literalLines.insert(integersIn: start...end) }
            }
        }
        var line = 1
        var offset = 0
        var replacements: [(NSRange, String)] = []
        while offset < text.length {
            let range = text.lineRange(for: NSRange(location: offset, length: 0))
            if !literalLines.contains(line) {
                let original = text.substring(with: range)
                let replacement = Tasks.toMarkdown(original)
                if original != replacement { replacements.append((range, replacement)) }
            }
            offset = NSMaxRange(range)
            line += 1
        }
        for (range, replacement) in replacements.reversed() {
            converted.replaceCharacters(in: range, with: replacement)
        }
        return converted as String
    }
}

struct MarkdownPreview: NSViewRepresentable {
    let source: String
    let ink: NSColor
    let paper: NSColor
    let font: NSFont
    let direction: NoteTextDirection
    var omitLeadingTitle = false
    var contentHeightChanged: ((CGFloat) -> Void)?

    private var compact: Bool { contentHeightChanged != nil }

    private final class HoverWebView: WKWebView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: ImageStore.scheme)
        let view = compact ? HoverWebView(frame: .zero, configuration: configuration)
                           : WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.contentHeightChanged = contentHeightChanged
        let style = "\(ink.cssColor)|\(paper.cssColor)|\(font.familyName ?? "")|\(font.pointSize)|\(direction.rawValue)|\(compact)|\(omitLeadingTitle)"
        guard coordinator.source != source || coordinator.style != style else { return }
        coordinator.source = source
        coordinator.style = style
        coordinator.imageIDs = Set(ImageStore.referencedIDs(in: source))
        view.underPageBackgroundColor = paper
        coordinator.render(page(includeRawHTML: false), htmlPage: { page(includeRawHTML: true) }, in: view)
    }

    private func page(includeRawHTML: Bool) -> String {
        let dir: String
        switch direction {
        case .automatic: dir = "auto"
        case .leftToRight: dir = "ltr"
        case .rightToLeft: dir = "rtl"
        }
        let family = (font.familyName ?? "").unicodeScalars.map {
            "\\" + String($0.value, radix: 16) + " "
        }.joined()
        let nonce = UUID().uuidString
        let palette = CodePalette(ink: ink)
        let compactCSS = compact ? """
        html { overflow: hidden; }
        body { display: flow-root; margin: 0; line-height: 1.3; }
        body > :last-child { margin-bottom: 0; }
        p, ul, ol, pre, blockquote, table, .noty-code-panel { margin-block: .2em .35em; }
        ul, ol { padding-inline-start: 1.4em; }
        img { max-height: 3.8em; object-fit: contain; }
        """ : ""
        return """
        <!doctype html><html dir="\(dir)"><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(ImageStore.scheme):; style-src 'nonce-\(nonce)'; base-uri 'none'; form-action 'none'">
        <meta http-equiv="x-dns-prefetch-control" content="off">
        <meta name="referrer" content="no-referrer">
        <style nonce="\(nonce)">
        html { background: \(paper.cssColor); color: \(ink.cssColor); }
        body { margin: 6px 20px 14px; font: \(font.pointSize)px "\(family)", -apple-system, sans-serif;
               line-height: 1.5; overflow-wrap: anywhere; }
        body > :first-child { margin-top: 0; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: .9em 0 .35em; }
        p, ul, ol, dl, pre, blockquote, table { margin: .5em 0 .85em; }
        a { color: inherit; text-decoration: underline; }
        blockquote { border-inline-start: 3px solid currentColor; padding-inline-start: .8em; opacity: .78; }
        pre { direction: ltr; overflow-x: auto; padding: .75em; }
        .noty-code-panel, pre, :not(pre) > code {
            background: \(ink.withAlphaComponent(0.08).cssColor); border-radius: 5px;
        }
        .noty-code-panel { margin: .5em 0 .85em; }
        .noty-code-panel pre { background: none; margin: 0; padding-top: .15em; }
        .noty-code-label { text-align: end; padding: .45em .8em 0; opacity: .7;
                           font: 600 .72em ui-monospace, monospace; }
        .syntax-keyword { color: \(palette.keyword.cssColor); font-weight: 600; }
        .syntax-type { color: \(palette.type.cssColor); }
        .syntax-string { color: \(palette.string.cssColor); }
        .syntax-number { color: \(palette.number.cssColor); }
        .syntax-comment { color: \(palette.comment.cssColor); }
        :not(pre) > code { padding: .1em .25em; }
        code { font: .95em ui-monospace, monospace; }
        table { display: block; border-collapse: collapse; overflow-x: auto; }
        th, td { border: 1px solid \(ink.withAlphaComponent(0.25).cssColor); padding: .2em .55em; }
        .noty-csv { margin: 0; padding: .2em .6em .6em; white-space: pre-wrap; }
        hr { border: 0; border-top: 1px solid \(ink.withAlphaComponent(0.3).cssColor); }
        img { max-width: 100%; height: auto; }
        li:has(> input[type=checkbox]), li:has(> p > input[type=checkbox]) { list-style: none; }
        input[type=checkbox] { appearance: none; box-sizing: border-box; position: relative;
            width: .68em; height: .68em; font: inherit; color: inherit; opacity: 1; background: transparent;
            border: 1px solid currentColor; border-radius: 0;
            margin: 0 .5em 0 -1.18em; vertical-align: .02em; }
        input[type=checkbox]:checked::after { content: ""; position: absolute;
            left: 24%; top: 4%; width: 29%; height: 57%; border: solid currentColor;
            border-width: 0 1px 1px 0; transform: rotate(43deg); }
        \(compactCSS)
        </style><body>\(GFM.html(source, includeRawHTML: includeRawHTML, decorateCode: true,
                                 omitLeadingTitle: omitLeadingTitle))</body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKURLSchemeHandler {
        // Preview is offline, even for raw HTML. Explicitly clicked web links
        // go through the navigation delegate rather than loading in the preview.
        @MainActor private static let offlineRules = Task { () -> WKContentRuleList? in
            let rules = """
            [
                {"trigger":{"url-filter":".*"},"action":{"type":"block"}},
                {"trigger":{"url-filter":"^about:blank"},"action":{"type":"ignore-previous-rules"}},
                {"trigger":{"url-filter":"^noty-img:"},"action":{"type":"ignore-previous-rules"}}
            ]
            """
            return try? await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "app.noty.offline-preview", encodedContentRuleList: rules)
        }
        var source: String?
        var style: String?
        var imageIDs: Set<String> = []
        var contentHeightChanged: ((CGFloat) -> Void)?
        private var pendingRender: Task<Void, Never>?
        private var navigation: WKNavigation?
        private var rulesInstalled = false

        @MainActor func render(_ safePage: @autoclosure @escaping () -> String,
                               htmlPage: @escaping () -> String, in view: WKWebView) {
            pendingRender?.cancel()
            pendingRender = Task { [weak self, weak view] in
                let rules = await Self.offlineRules.value
                guard !Task.isCancelled, let self, let view else { return }
                if let rules, !rulesInstalled {
                    view.configuration.userContentController.add(rules)
                    rulesInstalled = true
                }
                navigation = view.loadHTMLString(rulesInstalled ? htmlPage() : safePage(), baseURL: nil)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard contentHeightChanged != nil, navigation === self.navigation else { return }
            webView.evaluateJavaScript("Math.ceil(document.body.getBoundingClientRect().height)",
                                       in: nil, in: .defaultClient) { [weak self] result in
                guard let self, navigation === self.navigation,
                      case .success(let value) = result, let height = value as? NSNumber else { return }
                self.contentHeightChanged?(CGFloat(height.doubleValue))
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            if action.navigationType == .linkActivated {
                guard contentHeightChanged == nil else { decisionHandler(.cancel); return }
                if let url, url.scheme == "about", url.fragment != nil {
                    decisionHandler(.allow)
                    return
                }
                if let raw = url?.absoluteString, let external = EditorStyleEngine.openableURL(raw) {
                    NSWorkspace.shared.open(external)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(url?.absoluteString == "about:blank" ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            guard let url = task.request.url, let id = url.host, imageIDs.contains(id),
                  let image = ImageStore.image(id: id), let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                task.didFailWithError(URLError(.resourceUnavailable))
                return
            }
            task.didReceive(URLResponse(url: url, mimeType: "image/png",
                                        expectedContentLength: png.count, textEncodingName: nil))
            task.didReceive(png)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
    }
}

private extension NSColor {
    var cssColor: String {
        let color = usingColorSpace(.sRGB) ?? .black
        return "rgba(\(Int(color.redComponent * 255)), \(Int(color.greenComponent * 255)), \(Int(color.blueComponent * 255)), \(Int(color.alphaComponent * 100))%)"
    }
}
