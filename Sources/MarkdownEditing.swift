import AppKit
import Carbon.HIToolbox

enum MarkdownEditing {
    static let deleteLineShortcut = Shortcut(keyCode: UInt32(kVK_Delete), modifiers: UInt32(cmdKey))

    static func lineDeletion(in source: String, selection: NSRange) -> (range: NSRange, caret: Int)? {
        let text = source as NSString
        guard selection.location <= text.length,
              selection.length <= text.length - selection.location, text.length > 0 else { return nil }

        let firstLine = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let lastLocation = selection.length == 0 ? selection.location : NSMaxRange(selection) - 1
        var end = 0
        var contentsEnd = 0
        text.getLineStart(nil, end: &end, contentsEnd: &contentsEnd,
                          for: NSRange(location: lastLocation, length: 0))
        var start = firstLine.location
        if end == contentsEnd, start > 0 {
            text.getLineStart(nil, end: nil, contentsEnd: &start,
                              for: NSRange(location: start - 1, length: 0))
        }

        let range = NSRange(location: start, length: end - start)
        guard range.length > 0 else { return nil }
        let remaining = text.replacingCharacters(in: range, with: "") as NSString
        var nextStart = 0
        var nextEnd = 0
        remaining.getLineStart(&nextStart, end: nil, contentsEnd: &nextEnd,
                               for: NSRange(location: start, length: 0))
        let column = selection.location - firstLine.location
        let caret = min(nextStart + column, nextEnd)
        return (range, caret < nextEnd ? remaining.rangeOfComposedCharacterSequence(at: caret).location : caret)
    }

    static func linkURL(_ input: String) -> URL? {
        guard let url = EditorStyleEngine.openableURL(input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "mailto" ? !url.path.isEmpty : url.host?.isEmpty == false
        else { return nil }
        return url
    }

    static func link(label: String, url: URL) -> String {
        let escapedLabel = label.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
            .components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
        let destination = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
        return "[\(escapedLabel)](<\(destination)>)"
    }
}
