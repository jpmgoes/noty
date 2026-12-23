import AppKit

enum MarkdownFeatureTests {
    static func run(_ check: (Bool, String) -> Void) {
        func deleting(_ value: String, at location: Int, length: Int = 0) -> String? {
            guard let edit = MarkdownEditing.lineDeletion(in: value, selection: .init(location: location, length: length))
            else { return nil }
            return (value as NSString).replacingCharacters(in: edit.range, with: "")
        }

        check(deleting("first\nsecond\nthird", at: 8) == "first\nthird", "delete the whole logical line")
        check(deleting("first\nsecond", at: 12) == "first", "delete the preceding break at EOF")
        check(deleting("first\n", at: 6) == "first", "delete the empty trailing line")
        check(deleting("first\r\nsecond\r\nthird", at: 7) == "first\r\nthird", "preserve CRLF")
        check(deleting("first\nsecond\nthird", at: 2, length: 11) == "third", "delete full lines intersecting selection")
        check(deleting("first\nsecond\nthird", at: 2, length: 4) == "second\nthird",
              "exclude the following line when selection ends at its start")
        check(deleting("one", at: 1) == "", "deleting the only line keeps an empty editor")
        check(deleting("", at: 0) == nil, "deleting a line in an empty note does nothing")
        let caret = MarkdownEditing.lineDeletion(in: "ab\n👨‍👩‍👦", selection: .init(location: 1, length: 0))?.caret
        check(caret == 0, "do not place caret inside an emoji")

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
}
