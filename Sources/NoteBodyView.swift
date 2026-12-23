import SwiftUI

struct NoteBodyView: View {
    @Binding var text: String
    let palette: NoteColor
    let bridge: EditorBridge
    let autofocus: Bool
    let fontSize: CGFloat
    let markdownEnabled: Bool
    let textDirection: NoteTextDirection
    let styleToken: String
    var editable = true

    private enum Mode: CaseIterable {
        case editor, markdown, preview

        var title: String {
            switch self {
            case .editor: L10n.text("markdown.editor")
            case .markdown: L10n.text("markdown.source")
            case .preview: L10n.text("markdown.preview")
            }
        }

        var symbol: String {
            switch self {
            case .editor: "pencil"
            case .markdown: "chevron.left.forwardslash.chevron.right"
            case .preview: "eye"
            }
        }
    }

    private struct LinkSelection: Identifiable {
        let id = UUID()
        let source: String
        let range: NSRange
        let label: String
    }

    @State private var mode: Mode = .editor
    @State private var link: LinkSelection?
    @State private var linkAddress = ""
    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            modePicker
            ZStack {
                NoteTextView(text: $text, ink: NSColor(palette.ink), bridge: bridge,
                             autofocus: autofocus, fontSize: fontSize,
                             markdownEnabled: mode != .markdown && markdownEnabled,
                             textDirection: textDirection, styleToken: styleToken,
                             editable: editable && mode != .preview, rawMarkdown: mode == .markdown,
                             onInsertLink: beginLink)
                    .opacity(mode == .preview ? 0 : 1)
                    .allowsHitTesting(mode != .preview)
                    .accessibilityHidden(mode == .preview)
                if mode == .preview {
                    MarkdownPreview(source: text, ink: NSColor(palette.ink), paper: NSColor(palette.paper),
                                    font: NoteTextView.bodyFont(fontSize), direction: textDirection)
                }
            }
        }
    }

    private var modePicker: some View {
        HStack(spacing: 3) {
            ForEach(Mode.allCases, id: \.self) { option in
                Button {
                    mode = option
                    if option != .preview { bridge.focusText() }
                } label: {
                    Image(systemName: option.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 19)
                        .contentShape(Rectangle())
                        .background(palette.ink.opacity(mode == option ? 0.13 : 0),
                                    in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.ink.opacity(mode == option ? 0.95 : 0.55))
                .help(option.title)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(mode == option ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .popover(item: $link, arrowEdge: .top) { selection in
            linkForm(selection)
        }
    }

    private func beginLink(in editor: TaskTextView) {
        let source = editor.string
        let range = editor.selectedRange()
        guard range.location != NSNotFound else { return }
        let label = (source as NSString).substring(with: range)
        linkAddress = ""
        link = LinkSelection(source: source, range: range, label: label)
    }

    private func linkForm(_ selection: LinkSelection) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(L10n.text("format.link"), systemImage: "link")
                .font(Ink.bodyFont(12).weight(.semibold))
            TextField("https://example.com", text: $linkAddress)
                .textFieldStyle(.plain)
                .accessibilityLabel(L10n.text("markdown.link_address"))
                .padding(7)
                .background(palette.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                .focused($addressFocused)
                .onSubmit { saveLink(selection) }
            HStack {
                Spacer()
                Button(L10n.text("organize.cancel")) { closeLink() }
                Button(L10n.text("markdown.link_insert")) { saveLink(selection) }
                    .disabled(MarkdownEditing.linkURL(linkAddress) == nil)
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 270)
        .foregroundStyle(palette.ink)
        .tint(palette.ink)
        .background(palette.paper)
        .onAppear { addressFocused = true }
        .onExitCommand { closeLink() }
    }

    private func saveLink(_ selection: LinkSelection) {
        guard let url = MarkdownEditing.linkURL(linkAddress) else { return }
        guard let editor = bridge.textView as? TaskTextView,
              editor.string == selection.source, let storage = editor.textStorage else {
            closeLink()
            return
        }
        let label = selection.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement = MarkdownEditing.link(label: label.isEmpty ? url.absoluteString : label, url: url)
        editor.breakUndoCoalescing()
        guard editor.shouldChangeText(in: selection.range, replacementString: replacement) else { return }
        storage.replaceCharacters(in: selection.range, with: replacement)
        editor.didChangeText()
        editor.setSelectedRange(NSRange(location: selection.range.location + replacement.utf16.count, length: 0))
        editor.breakUndoCoalescing()
        closeLink()
    }

    private func closeLink() {
        link = nil
        DispatchQueue.main.async { bridge.focusText() }
    }
}
