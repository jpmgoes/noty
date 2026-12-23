import AppKit

extension NSAttributedString.Key {
    static let notyTaskBox = NSAttributedString.Key("notyTaskBox")
    static let notyCodeHeader = NSAttributedString.Key("notyCodeHeader")
    static let notyTable = NSAttributedString.Key("notyTable")
}

struct MarkdownTask {
    let syntax: NSRange
    let checkmark: NSRange
    let checked: Bool

    private static let pattern = try! NSRegularExpression(
        pattern: #"^[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+\[([ xX])\](?=[ \t]|$)"#)

    init?(_ line: String) {
        let text = line as NSString
        guard let match = Self.pattern.firstMatch(in: line, range: NSRange(location: 0, length: text.length)),
              let marker = line.firstIndex(where: { $0 != " " && $0 != "\t" }) else { return nil }
        let start = marker.utf16Offset(in: line)
        syntax = NSRange(location: start, length: match.range.upperBound - start)
        checkmark = match.range(at: 1)
        checked = text.substring(with: checkmark) != " "
    }
}

struct MarkdownCheckbox {
    let checked: Bool
    let ink: NSColor
    let size: CGFloat

    func draw(at baseline: NSPoint) {
        let side = size * 0.56
        let box = NSRect(x: baseline.x + 1, y: baseline.y - side - 1, width: side, height: side)
        ink.setStroke()
        let border = NSBezierPath(rect: box)
        border.lineWidth = max(0.8, size * 0.065)
        border.stroke()
        if checked {
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: box.minX + side * 0.19, y: box.midY))
            tick.line(to: NSPoint(x: box.minX + side * 0.42, y: box.minY + side * 0.73))
            tick.line(to: NSPoint(x: box.minX + side * 0.82, y: box.minY + side * 0.24))
            tick.lineWidth = border.lineWidth
            tick.stroke()
        }
    }
}

struct CSVTable {
    let rows: [[String]]
    var columnCount: Int { rows.map(\.count).max() ?? 0 }

    init?(_ source: String) {
        let commaRows = Self.parse(source, delimiter: ",")
        let semicolonRows = source.contains(";") && (commaRows?.first?.count ?? 0) <= 1
            ? Self.parse(source, delimiter: ";") : nil
        if let semicolonRows, (semicolonRows.first?.count ?? 0) > 1 {
            rows = semicolonRows
        } else if let commaRows, !commaRows.isEmpty {
            rows = commaRows
        } else {
            return nil
        }
    }

    private static func parse(_ source: String, delimiter: Character) -> [[String]]? {
        enum State { case start, plain, quoted, afterQuote }
        var state: State = .start
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""

        func finishField() {
            row.append(field)
            field = ""
            state = .start
        }

        for character in source {
            if state == .quoted {
                if character == "\"" { state = .afterQuote }
                else { field.append(character) }
            } else if character == delimiter {
                finishField()
            } else if character.isNewline {
                finishField()
                rows.append(row)
                row = []
            } else if character == "\"" {
                switch state {
                case .start: state = .quoted
                case .afterQuote: field.append(character); state = .quoted
                case .plain, .quoted: return nil
                }
            } else {
                guard state != .afterQuote else { return nil }
                field.append(character)
                state = .plain
            }
        }
        guard state != .quoted else { return nil }
        if state != .start || !row.isEmpty {
            finishField()
            rows.append(row)
        }
        return rows
    }
}

/// Draws a native table in the space reserved by the first source line.
final class LiveCSVTable: NSObject {
    let table: CSVTable
    let font: NSFont
    let ink: NSColor
    private let rowHeights: [CGFloat]
    let headerHeight: CGFloat = 19

    init(table: CSVTable, font: NSFont, ink: NSColor) {
        self.table = table
        self.font = font
        self.ink = ink
        rowHeights = table.rows.map { row in
            CGFloat(row.map { $0.components(separatedBy: .newlines).count }.max() ?? 1)
                * ceil(font.ascender - font.descender + font.leading) + 8
        }
    }

    var height: CGFloat { rowHeights.reduce(headerHeight + 6, +) }

    func draw(in rect: NSRect) {
        guard rect.width > 2, table.columnCount > 0 else { return }
        let columns = table.columnCount
        let width = rect.width / CGFloat(columns)
        let fill = ink.withAlphaComponent(0.06)
        let border = ink.withAlphaComponent(0.25)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        var y = rect.minY + headerHeight
        for (rowIndex, row) in table.rows.enumerated() {
            let height = rowHeights[rowIndex]
            for column in 0..<columns {
                let cell = NSRect(x: rect.minX + CGFloat(column) * width, y: y,
                                  width: width, height: height)
                if rowIndex == 0 {
                    fill.setFill()
                    NSBezierPath(rect: cell).fill()
                }
                border.setStroke()
                let path = NSBezierPath(rect: cell)
                path.lineWidth = 0.5
                path.stroke()
                if row.indices.contains(column), width > 12 {
                    let face = rowIndex == 0 ? NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) : font
                    (row[column] as NSString).draw(with: cell.insetBy(dx: 6, dy: 3),
                                                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                                   attributes: [.font: face, .foregroundColor: ink, .paragraphStyle: paragraph])
                }
            }
            y += height
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

struct LiveCodeHeader {
    let label: String
    let ink: NSColor
    let fontSize: CGFloat
}
