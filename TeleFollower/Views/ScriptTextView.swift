import AppKit
import SwiftUI

struct ScriptTextView: NSViewRepresentable {
    var text: String
    var script: StructuralScript?
    var cursor: StructuralCursor
    var settings: AppSettings
    var presentationMode: Bool
    var onWordClick: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onWordClick: onWordClick)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = presentationMode
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = ClickableTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 44, height: 34)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.onClickCharacter = { characterIndex in
            guard let script else { return }
            if let word = script.words.first(where: { $0.textRange.contains(characterIndex) }) {
                onWordClick(word.id)
            }
        }

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        textView.onClickCharacter = { characterIndex in
            guard let script else { return }
            if let word = script.words.first(where: { $0.textRange.contains(characterIndex) }) {
                onWordClick(word.id)
            }
        }
        textView.textStorage?.setAttributedString(makeAttributedString())
        textView.textContainerInset = NSSize(width: presentationMode ? 72 : 44, height: presentationMode ? 56 : 34)
        scrollView.autohidesScrollers = presentationMode
        scrollToCursor(in: textView, scrollView: scrollView)
    }

    private func makeAttributedString() -> NSAttributedString {
        let attributed = NSMutableAttributedString(string: text)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = settings.lineHeightMultiple
        paragraph.paragraphSpacing = settings.fontSize * 0.42
        let font = NSFont.systemFont(ofSize: settings.fontSize, weight: .regular)
        attributed.addAttributes([
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ], range: NSRange(location: 0, length: (text as NSString).length))

        guard let script else { return attributed }
        for word in script.words {
            let range = NSRange(location: word.textRange.location, length: word.textRange.length)
            if word.id <= cursor.committedWordIndex {
                attributed.addAttributes([
                    .backgroundColor: NSColor.systemTeal.withAlphaComponent(0.25),
                    .foregroundColor: NSColor.secondaryLabelColor
                ], range: range)
            } else if word.id <= cursor.provisionalWordIndex {
                attributed.addAttributes([
                    .backgroundColor: NSColor.systemYellow.withAlphaComponent(0.28),
                    .foregroundColor: NSColor.labelColor
                ], range: range)
            } else if word.isOptional {
                attributed.addAttributes([
                    .foregroundColor: NSColor.tertiaryLabelColor
                ], range: range)
            }
        }

        if let word = script.word(id: max(0, cursor.provisionalWordIndex)) {
            attributed.addAttributes([
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: NSColor.systemBlue
            ], range: NSRange(location: word.textRange.location, length: word.textRange.length))
        }
        return attributed
    }

    private func scrollToCursor(in textView: NSTextView, scrollView: NSScrollView) {
        guard let script, let word = script.word(id: max(0, cursor.provisionalWordIndex)) else { return }
        let range = NSRange(location: word.textRange.location, length: word.textRange.length)
        guard let layout = textView.layoutManager, let container = textView.textContainer else { return }
        layout.ensureLayout(for: container)
        let glyphRange = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphRange, in: container)
        rect.origin.x += textView.textContainerInset.width
        rect.origin.y += textView.textContainerInset.height
        let visible = scrollView.contentView.bounds
        let targetY = max(0, rect.origin.y - visible.height * 0.32)
        scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: targetY))
    }

    final class Coordinator {
        var textView: ClickableTextView?
        let onWordClick: (Int) -> Void

        init(onWordClick: @escaping (Int) -> Void) {
            self.onWordClick = onWordClick
        }
    }
}

final class ClickableTextView: NSTextView {
    var onClickCharacter: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let layoutManager, let textContainer else {
            super.mouseDown(with: event)
            return
        }
        let containerPoint = NSPoint(
            x: point.x - textContainerInset.width,
            y: point.y - textContainerInset.height
        )
        let glyphIndex = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        onClickCharacter?(characterIndex)
        super.mouseDown(with: event)
    }
}
