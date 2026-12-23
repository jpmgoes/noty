import AppKit
import Carbon.HIToolbox

enum MarkdownFeatureTests {
    static func run(_ check: (Bool, String) -> Void) {
        func deleting(_ value: String, at location: Int, length: Int = 0) -> String? {
            guard let range = MarkdownEditing.rangeToDeleteBeforeCursor(
                in: value, selection: NSRange(location: location, length: length))
            else { return nil }
            return (value as NSString).replacingCharacters(in: range, with: "")
        }

        check(deleting("first\nsecond\nthird", at: 8) == "first\ncond\nthird", "keep the suffix and surrounding lines")
        check(deleting("first\nsecond", at: 12) == "first\n", "at end of note, preserve the preceding line break")
        check(deleting("first\nsecond", at: 6) == "firstsecond", "at line start, join it to the previous line")
        check(deleting("first\r\nsecond\r\nthird", at: 7) == "firstsecond\r\nthird", "join lines across CRLF")
        check(deleting("first\n", at: 6) == "first", "join a trailing empty line to the previous line")
        check(deleting("first\nsecond\nthird", at: 8, length: 2) == "first\nnd\nthird", "delete a selection and its line prefix")
        check(deleting("first\nsecond\nthird", at: 2, length: 6) == "cond\nthird", "delete through the end of a multiline selection")
        check(deleting("one", at: 0) == nil && deleting("", at: 0) == nil, "at the start of a note, do nothing")
        check(deleting("🙂ok", at: 2) == "ok", "delete the whole emoji with a UTF-16 caret")
        deleteShortcutAndUndo(check)

        let source = """
        # Heading

        | Left | Right |
        | --- | ---: |
        | **bold** | ~~strike~~ |

        - [ ] todo
        - [x] done
        - plain item

        [label][reference] and www.example.com

        ~~~swift
        - [ ] a literal marker
        ☑ literal legacy marker
        ~~~

        ☑ legacy task

        [reference]: https://example.com/a_(b)
        """
        let output = GFM.html(source)
        for expected in ["<h1>Heading</h1>", "<table>", "<strong>bold</strong>", "<del>strike</del>",
                         "type=\"checkbox\"", "checked", "<li>plain item</li>", "href=\"https://example.com/a_(b)\"",
                         "href=\"http://www.example.com\"", "class=\"language-swift\"",
                         "- [ ] a literal marker", "☑ literal legacy marker", "legacy task"] {
            check(output.contains(expected), "GFM output includes \(expected)")
        }
        check(output.components(separatedBy: "type=\"checkbox\"").count == 4,
              "render both GFM and legacy tasks, including after a code block")

        let hoverSource = "Planning\n\n- [ ] Review **notes**\n- [x] Open [the link][ref]\n\n[ref]: https://example.com"
        let hover = GFM.html(hoverSource, decorateCode: true, omitLeadingTitle: true)
        check(!hover.contains("Planning") && hover.contains("type=\"checkbox\"") &&
              hover.contains("checked") && hover.contains("<strong>notes</strong>") &&
              hover.contains("href=\"https://example.com\""),
              "hover card omits the derived title and renders tasks, styling and reference links")
        check(GFM.html(hoverSource).contains("Planning"), "a separately titled note keeps its first body line")
        let continued = GFM.html("Planning\nRead **this**", omitLeadingTitle: true)
        check(!continued.contains("Planning") && continued.contains("<strong>this</strong>"),
              "removing a derived title keeps the rest of the paragraph")
        let code = GFM.html("~~~csv\nName,Status\nAda,Done\n~~~", decorateCode: true, omitLeadingTitle: true)
        check(code.contains("noty-csv") && code.contains("<td>Ada</td>"),
              "hover preview keeps an opening CSV block intact")

        let address = "https://example.com/a_(b)?x=1&y=2"
        if let url = MarkdownEditing.linkURL(address) {
            let output = GFM.html(MarkdownEditing.link(label: "link [label] 😃", url: url))
            check(output.contains(">link [label] 😃</a>"), "link label round-trips")
            check(output.contains("href=\"https://example.com/a_(b)?x=1&amp;y=2\""), "link destination round-trips")
        } else {
            check(false, "accept a well-formed HTTPS link")
        }
        check(MarkdownEditing.linkURL("mailto:someone@example.com") != nil, "accept mail links")
        check(MarkdownEditing.linkURL("https:///path") == nil, "require a host for web links")
        check(MarkdownEditing.linkURL("file:///private") == nil, "do not accept file links")

        let html = GFM.html("<details><summary>Open</summary>Body</details>\n\nPlain <style>Demo</style>", includeRawHTML: true)
        check(html.contains("<details><summary>Open</summary>"), "preview preserves ordinary GFM HTML")
        check(html.contains("&lt;style>"), "GFM tagfilter escapes disallowed tags")
        check(!GFM.html("<details>Body</details>").contains("<details>"), "safe preview fallback omits raw HTML")
    }
    private static func deleteShortcutAndUndo(_ check: (Bool, String) -> Void) {
        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 400, height: 200)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let storage = NSTextStorage()
        let layout = HidingLayoutManager()
        let container = NSTextContainer(size: frame.size)
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let view = TaskTextView(frame: frame, textContainer: container)
        view.allowsUndo = true
        window.contentView = view
        guard let undo = view.undoManager else {
            check(false, "editor must have an undo manager")
            return
        }
        undo.groupsByEvent = false
        let original = "first\nsecond\nthird"
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                     timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                     characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}",
                                     isARepeat: false, keyCode: UInt16(kVK_Delete))!
        for raw in [false, true] {
            view.editsRawMarkdown = raw
            view.string = original
            view.setSelectedRange(NSRange(location: 8, length: 0))
            undo.removeAllActions()
            undo.beginUndoGrouping()
            view.keyDown(with: event)
            undo.endUndoGrouping()
            check(view.string == "first\ncond\nthird", "Cmd+Backspace deletes only the line prefix")
            check(view.selectedRange() == NSRange(location: 6, length: 0), "caret lands before the remainder")
            undo.undo()
            check(view.string == original, "one Undo restores the deleted text")
        }
    }
}
