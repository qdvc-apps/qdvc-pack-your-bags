import AppKit
import PackYourBagsCore
import UniformTypeIdentifiers

/// Saves the packing list as Markdown or PDF, through a save panel.
@MainActor
enum PackingListExport {
    static func saveMarkdown(_ trip: Trip, suggestedName: String) {
        save(suggestedName: suggestedName, type: UTType(filenameExtension: "md") ?? .plainText) { url in
            try Data(trip.packingList().markdown.utf8).write(to: url, options: .atomic)
        }
    }

    static func savePDF(_ trip: Trip, suggestedName: String) {
        save(suggestedName: suggestedName, type: .pdf) { url in
            try pdfData(trip.packingList()).write(to: url, options: .atomic)
        }
    }

    private static func save(suggestedName: String, type: UTType, write: @escaping (URL) throws -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = suggestedName + " packing list"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try write(url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// A paginated A4 PDF: title, then each bag with its contents as a checklist.
    static func pdfData(_ list: PackingList) -> Data {
        let text = NSMutableAttributedString()
        func add(_ s: String, _ font: NSFont, _ colour: NSColor = .black, indent: CGFloat = 0, spaceAfter: CGFloat = 4) {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = indent
            style.headIndent = indent + 16
            style.paragraphSpacing = spaceAfter
            text.append(NSAttributedString(string: s + "\n", attributes: [
                .font: font, .foregroundColor: colour, .paragraphStyle: style,
            ]))
        }
        add(list.title, .systemFont(ofSize: 22, weight: .bold), spaceAfter: 2)
        if !list.subtitle.isEmpty { add(list.subtitle, .systemFont(ofSize: 11), .darkGray, spaceAfter: 14) }
        for section in list.sections {
            add(section.title, .systemFont(ofSize: 15, weight: .semibold), spaceAfter: 1)
            if !section.subtitle.isEmpty { add(section.subtitle, .systemFont(ofSize: 10), .darkGray, spaceAfter: 6) }
            if section.lines.isEmpty { add("Nothing yet.", .systemFont(ofSize: 11), .gray) }
            for line in section.lines {
                let box = line.ticked ? "☑︎" : "☐"
                let detail = line.detail.isEmpty ? "" : "  —  \(line.detail)"
                add("\(box)  \(line.text)\(detail)", .systemFont(ofSize: 11), indent: CGFloat(line.depth) * 18,
                    spaceAfter: 2)
            }
            add("", .systemFont(ofSize: 6))
        }

        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595, height: 842)
        info.topMargin = 48
        info.bottomMargin = 48
        info.leftMargin = 54
        info.rightMargin = 54
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false

        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.textStorage?.setAttributedString(text)
        if let container = view.textContainer {
            view.layoutManager?.ensureLayout(for: container)
            let used = view.layoutManager?.usedRect(for: container).height ?? 800
            view.setFrameSize(NSSize(width: width, height: ceil(used) + 20))
        }

        let data = NSMutableData()
        let op = NSPrintOperation.pdfOperation(with: view, inside: view.bounds, to: data, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        op.run()
        return data as Data
    }
}
