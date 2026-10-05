import AppKit
import IslandCore

/// Draws the image and the marks and takes the mouse and keys (Task 7 fills this in).
final class AnnotateCanvasView: NSView {
    let model: AnnotateModel

    init(model: AnnotateModel) {
        self.model = model
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }
}
