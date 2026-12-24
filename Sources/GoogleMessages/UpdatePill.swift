import AppKit

/// A small accent-colored capsule that says "Update". It sits in the title bar and appears only
/// when a new version has been downloaded and verified. Clicking it restarts the app into that version.
final class UpdatePill: NSButton {
    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageLeading
        image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        contentTintColor = .white
        attributedTitle = NSAttributedString(string: "Update", attributes: [
            .foregroundColor: NSColor.white,
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
        ])
        target = nil  // reaches AppDelegate through the responder chain
        action = #selector(AppDelegate.installUpdateNow(_:))
        toolTip = "A new version is ready. Click to restart the app and use it."
        setAccessibilityLabel("Update ready. Restart to install.")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 18, height: 22)
    }

    // Draw the capsule, then let the button draw its icon and title on top.
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = rect.height / 2
        (isHighlighted ? NSColor.controlAccentColor.blended(withFraction: 0.25, of: .black)
                       : NSColor.controlAccentColor)?.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        super.draw(dirtyRect)
    }
}
