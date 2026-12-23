import AppKit

enum LiveMarkdownTests {
    static func run(_ check: (Bool, String) -> Void) {
        check(MarkdownTask("- [ ]")?.checked == false, "show the box before task text is entered")
        check(MarkdownTask("  2. [X] done")?.checked == true, "indented ordered tasks can be checked")
        check(MarkdownTask("- [x]suffix") == nil, "text joined to the marker is not a task")
        check(CSVTable("name,notes\r\nJosé,\"a,b\"\r\nAna,\"he said \"\"hi\"\"\"\r\n")?.rows ==
              [["name", "notes"], ["José", "a,b"], ["Ana", "he said \"hi\""]], "CSV quotes and CRLF")
        check(CSVTable("name;note\n\"Ana\";\"long\nnote\"")?.rows ==
              [["name", "note"], ["Ana", "long\nnote"]], "semicolon and multiline CSV fields")
        check(CSVTable("A,B\nfirst,")?.rows == [["A", "B"], ["first", ""]], "preserve empty trailing fields")
        check(CSVTable("A,B\n\"unfinished") == nil, "leave malformed CSV editable")

        let source = "- [ ] task\n\n~~~csv\nName,Count\nAna,12\n~~~\n\n~~~json\n{\"name\": \"Ana\", \"n\": 12}\n~~~\nEnd"
        let text = source as NSString
        let storage = NSTextStorage(string: source)
        let layout = HidingLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 450, height: 2_000))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let view = TaskTextView(frame: NSRect(x: 0, y: 0, width: 450, height: 350), textContainer: container)

        let full = NSRange(location: 0, length: text.length)
        let csvFence = text.range(of: "~~~csv")
        let csvCell = text.range(of: "Ana,12")
        func style(_ selection: NSRange, ranges: [NSRange], markdown: Bool = true) {
            EditorStyleEngine.apply(to: view, ranges: ranges, revealing: text.lineRange(for: selection),
                                    ink: .black, size: 13, markdownEnabled: markdown,
                                    bodyFont: { NSFont.systemFont(ofSize: $0) }, isCompletedTask: { _ in false })
        }
        style(.init(location: 0, length: 0), ranges: [full])
        check((storage.attribute(.notyTaskBox, at: 0, effectiveRange: nil) as? MarkdownCheckbox)?.checked == false,
              "a Markdown checkbox is projected on the active line")
        check(storage.attribute(.notyHidden, at: 2, effectiveRange: nil) != nil, "hide the task syntax")
        check(storage.attribute(.notyTable, at: csvFence.location, effectiveRange: nil) is LiveCSVTable,
              "CSV has a native table away from the caret")
        check(storage.attribute(.notyHidden, at: csvCell.location, effectiveRange: nil) != nil,
              "hide the CSV source while showing the table")
        style(csvCell, ranges: [text.lineRange(for: csvCell)])
        check(storage.attribute(.notyTable, at: csvFence.location, effectiveRange: nil) == nil,
              "moving into the table restores the source on other lines too")
        check(storage.attribute(.notyHidden, at: csvCell.location, effectiveRange: nil) == nil,
              "the selected CSV cell stays editable")
        style(.init(location: 0, length: 0), ranges: [full], markdown: false)
        check(storage.attribute(.notyTaskBox, at: 0, effectiveRange: nil) == nil,
              "source mode does not draw a custom checkbox")
        check(view.string == source, "style changes keep the Markdown string")

        let html = GFM.html(source, decorateCode: true)
        check(html.contains("<th>Name</th>") && html.contains("<td>Ana</td>"), "CSV preview has real table cells")
        check(html.contains(">JSON</div>") && html.contains("syntax-string") && html.contains("syntax-number"),
              "preview labels and colors JSON")
        check(GFM.html("~~~csv\nhead\n<em>\n~~~", decorateCode: true).contains("<td>&lt;em&gt;</td>"),
              "CSV values remain literal in HTML output")
    }
}
