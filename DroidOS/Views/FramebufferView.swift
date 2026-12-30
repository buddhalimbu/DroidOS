import SwiftUI
import UIKit

/// Shows the Android screen and turns touches into pointer events.
struct FramebufferView: UIViewRepresentable {
    let client: VNCClient
    let image: CGImage?
    let size: CGSize

    func makeUIView(context: Context) -> FramebufferUIView {
        let view = FramebufferUIView()
        view.client = client
        return view
    }

    func updateUIView(_ view: FramebufferUIView, context: Context) {
        view.client = client
        view.framebufferSize = size
        view.layer.contents = image
    }
}

final class FramebufferUIView: UIView {
    weak var client: VNCClient?
    var framebufferSize: CGSize = .zero
    private var lastScrollY: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = false
        layer.contentsGravity = .resizeAspect
        layer.magnificationFilter = .linear
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(twoFingerScroll(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        addGestureRecognizer(scroll)
        isAccessibilityElement = true
        accessibilityLabel = "Android screen"
        accessibilityTraits = .allowsDirectInteraction
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The part of the view the screen image fills.
    private var imageRect: CGRect {
        guard framebufferSize.width > 0, framebufferSize.height > 0 else { return bounds }
        let scale = min(bounds.width / framebufferSize.width, bounds.height / framebufferSize.height)
        let w = framebufferSize.width * scale
        let h = framebufferSize.height * scale
        return CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    private func framebufferPoint(_ touch: UITouch) -> (Int, Int) {
        let p = touch.location(in: self)
        let rect = imageRect
        let x = (p.x - rect.minX) / rect.width * framebufferSize.width
        let y = (p.y - rect.minY) / rect.height * framebufferSize.height
        return (Int(x), Int(y))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let (x, y) = framebufferPoint(touch)
        client?.pointer(x: x, y: y, buttons: 0)
        client?.pointer(x: x, y: y, buttons: 1)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let (x, y) = framebufferPoint(touch)
        client?.pointer(x: x, y: y, buttons: 1)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let (x, y) = framebufferPoint(touch)
        client?.pointer(x: x, y: y, buttons: 0)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }

    /// Two fingers send mouse-wheel steps, for lists that don't scroll by dragging.
    @objc private func twoFingerScroll(_ pan: UIPanGestureRecognizer) {
        let location = pan.location(in: self)
        let rect = imageRect
        let x = Int((location.x - rect.minX) / rect.width * framebufferSize.width)
        let y = Int((location.y - rect.minY) / rect.height * framebufferSize.height)
        switch pan.state {
        case .began:
            lastScrollY = pan.translation(in: self).y
        case .changed:
            let dy = pan.translation(in: self).y - lastScrollY
            if abs(dy) >= 24 {
                let button: UInt8 = dy > 0 ? 8 : 16 // wheel up / wheel down
                client?.pointer(x: x, y: y, buttons: button)
                client?.pointer(x: x, y: y, buttons: 0)
                lastScrollY = pan.translation(in: self).y
            }
        default:
            break
        }
    }
}

/// An invisible text field that brings up the iPhone keyboard and forwards typing.
struct KeyboardCatcher: UIViewRepresentable {
    @Binding var active: Bool
    let client: VNCClient

    func makeUIView(context: Context) -> KeyCatcherField {
        let field = KeyCatcherField()
        field.client = client
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.keyboardAppearance = .dark
        field.tintColor = .clear
        field.textColor = .clear
        field.onEnd = { DispatchQueue.main.async { active = false } }
        return field
    }

    func updateUIView(_ field: KeyCatcherField, context: Context) {
        field.client = client
        if active, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        } else if !active, field.isFirstResponder {
            DispatchQueue.main.async { field.resignFirstResponder() }
        }
    }
}

final class KeyCatcherField: UITextField {
    weak var client: VNCClient?
    var onEnd: (() -> Void)?

    override var hasText: Bool { true } // keeps Backspace working on an empty field

    override func insertText(_ text: String) {
        client?.type(text)
    }

    override func deleteBackward() {
        client?.tap(KeyMap.backspace)
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        onEnd?()
        return result
    }
}
