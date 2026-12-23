import AppKit
import Carbon.HIToolbox

enum MarkdownEditing {
    static let deleteToLineStartShortcut = Shortcut(keyCode: UInt32(kVK_Delete), modifiers: UInt32(cmdKey))

    static func rangeToDeleteBeforeCursor(in source: String, selection: NSRange) -> NSRange? {
        let text = source as NSString
        guard selection.location <= text.length,
              selection.length <= text.length - selection.location else { return nil }

        var start = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
        if selection.length == 0, start == selection.location, start > 0 {
            // At the beginning of a line, join it to the previous one.
            text.getLineStart(nil, end: nil, contentsEnd: &start,
                              for: NSRange(location: start - 1, length: 0))
        }

        let end = NSMaxRange(selection)
        return end > start ? NSRange(location: start, length: end - start) : nil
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
