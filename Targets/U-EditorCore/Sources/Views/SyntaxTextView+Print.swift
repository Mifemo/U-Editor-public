import AppKit

/// File ▸ Print… without a preview: the source with its syntax colors and line numbers.
extension SyntaxTextView {
    @objc func handlePrintSource(_ note: Notification) {
        guard isTarget(of: note) else { return }
        printSource()
    }

    func printSource() {
        guard let textStorage else { return }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        let width = info.paperSize.width - info.leftMargin - info.rightMargin

        // The text with a gray, right-aligned line number in front of every line; printed on white.
        let source = NSMutableAttributedString(attributedString: textStorage)
        source.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: source.length))
        let ns = source.string as NSString
        var starts: [Int] = [0]
        for index in 0..<ns.length where ns.character(at: index) == 10 { starts.append(index + 1) }
        let digits = String(starts.count).count
        let numberFont = NSFont.monospacedDigitSystemFont(ofSize: max(7, editorFont.pointSize - 2), weight: .regular)
        let numberAttributes: [NSAttributedString.Key: Any] = [.font: numberFont, .foregroundColor: NSColor.gray]
        for (index, start) in starts.enumerated().reversed() {
            let number = String(repeating: " ", count: digits - String(index + 1).count) + "\(index + 1)  "
            source.insert(NSAttributedString(string: number, attributes: numberAttributes), at: start)
        }
        // Dark themes use light text: print it dark on paper.
        if NSColor(theme.backgroundColor).usingColorSpace(.sRGB).map({ $0.brightnessComponent < 0.5 }) ?? false {
            source.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: source.length)) { value, range, _ in
                guard let color = (value as? NSColor)?.usingColorSpace(.sRGB) else { return }
                let darker = NSColor(calibratedHue: color.hueComponent, saturation: color.saturationComponent,
                                     brightness: min(color.brightnessComponent, 0.45), alpha: 1)
                source.addAttribute(.foregroundColor, value: darker, range: range)
            }
        }

        let printView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        printView.isEditable = false
        printView.backgroundColor = .white
        printView.drawsBackground = true
        printView.textContainer?.widthTracksTextView = true
        printView.textStorage?.setAttributedString(source)
        printView.sizeToFit()
        let operation = NSPrintOperation(view: printView, printInfo: info)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        if let window {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }
}
