import SwiftUI

/// The part of the photo on screen while zoomed in.
struct Look: Equatable, Sendable {
    /// From 0 to 1, from the top left.
    let part: CGRect
    /// In pixels of the screen.
    let width: Double
}

/// A sharper piece to lay over the photo.
struct Detail {
    let image: UIImage
    /// As in `Look`.
    let part: CGRect
}

/// The photo to pinch, drag and double tap. UIKit's scroll view, because it hands swipes on to the pages around it as
/// long as the photo is not zoomed in.
struct ZoomView: UIViewRepresentable {
    let image: UIImage
    let detail: Detail?
    /// Zooms out again as soon as another photo is shown.
    let isCurrent: Bool
    /// While editing, a drag must not leave the photo.
    let isEditing: Bool
    /// Takes the spot that is tapped, from 0 to 1. Nil while none is looked for.
    let pick: ((CGPoint) -> Void)?
    @Binding var isHolding: Bool
    /// Called when the photo comes to rest, with nil if it is not zoomed in.
    let look: (Look?) -> Void

    func makeUIView(context: Context) -> ZoomScrollView { ZoomScrollView() }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        view.show(image)
        view.detail = detail
        view.pick = pick
        view.look = look
        view.hold = { isHolding = $0 }
        view.alwaysBounceHorizontal = isEditing
        if !isCurrent { view.zoomScale = 1 }
    }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    var pick: ((CGPoint) -> Void)?
    var hold: ((Bool) -> Void)?
    var look: ((Look?) -> Void)?
    var detail: Detail? {
        didSet {
            sharp.image = detail?.image
            placeDetail()
        }
    }
    private let photo = UIImageView(), sharp = UIImageView()
    /// The size of this view that the photo was last fitted to.
    private var fitted = CGSize.zero
    /// The part of the photo in the middle of the screen, from 0 to 1.
    private var middle = CGPoint(x: 0.5, y: 0.5)
    private var isFitting = false
    private var lastDoubleTap = 0.0

    init() {
        super.init(frame: .zero)
        addSubview(photo)
        photo.addSubview(sharp)
        delegate = self
        maximumZoomScale = 8
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        double.numberOfTapsRequired = 2
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
        press.minimumPressDuration = 0.2
        for recognizer in [double, UITapGestureRecognizer(target: self, action: #selector(tapped)), press] {
            addGestureRecognizer(recognizer)
        }
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: UIImage) {
        guard image !== photo.image else { return }
        // The camera JPEG and the RAW may differ by a pixel. A new crop starts over.
        let old = photo.image.map { $0.size.width / $0.size.height } ?? 0
        photo.image = image
        if abs(old / (image.size.width / image.size.height) - 1) > 0.02 {
            zoomScale = 1
            fitted = .zero
            setNeedsLayout()
        }
    }

    /// Fits the photo again when there is more or less room, and keeps the zoom and the place.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != fitted, bounds.width > 0, bounds.height > 0, let size = photo.image?.size else { return }
        isFitting = true
        let zoom = zoomScale, scale = min(bounds.width / size.width, bounds.height / size.height)
        fitted = bounds.size
        zoomScale = 1
        photo.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        contentSize = photo.frame.size
        zoomScale = zoom
        center(photo.frame.size)
        func offset(_ middle: CGFloat, _ content: CGFloat, _ room: CGFloat) -> CGFloat {
            content <= room ? (content - room) / 2 : min(max(middle * content - room / 2, 0), content - room)
        }
        contentOffset = CGPoint(
            x: offset(middle.x, photo.frame.width, bounds.width), y: offset(middle.y, photo.frame.height, bounds.height)
        )
        isFitting = false
        placeDetail()
        rested()
    }

    private func placeDetail() {
        let size = photo.bounds.size, part = detail?.part ?? .zero
        sharp.frame = CGRect(
            x: part.minX * size.width, y: part.minY * size.height, width: part.width * size.width, height: part.height * size.height
        )
    }

    private func rested() {
        let size = photo.frame.size, seen = bounds.intersection(photo.frame)
        var now: Look?
        if zoomScale > 1.01, !seen.isEmpty {
            now = Look(
                part: CGRect(
                    x: seen.minX / size.width, y: seen.minY / size.height, width: seen.width / size.width, height: seen.height / size.height
                ),
                width: Double(seen.width * traitCollection.displayScale)
            )
        }
        // Later, because this can come while SwiftUI is still updating.
        Task { look?(now) }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { rested() }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { rested() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { rested() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { rested() }
    }

    private func center(_ content: CGSize) {
        let x = max(0, (bounds.width - content.width) / 2), y = max(0, (bounds.height - content.height) / 2)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { center(photo.frame.size) }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isFitting, bounds.size == fitted, photo.frame.width > 0, photo.frame.height > 0 else { return }
        middle = CGPoint(x: bounds.midX / photo.frame.width, y: bounds.midY / photo.frame.height)
    }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        // Two quick tries with the eyedropper are no double tap.
        // While the zoom still moves, the scale already says where it goes, so another tap would turn it around.
        let now = CACurrentMediaTime()
        guard pick == nil, now - lastDoubleTap > 0.5 else { return }
        lastDoubleTap = now
        if zoomScale > 1.01 { return setZoomScale(1, animated: true) }
        let spot = recognizer.location(in: photo), size = CGSize(width: bounds.width / 2, height: bounds.height / 2)
        zoom(to: CGRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let spot = recognizer.location(in: photo)
        guard photo.bounds.contains(spot) else { return }
        pick?(CGPoint(x: spot.x / photo.bounds.width, y: spot.y / photo.bounds.height))
    }

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: hold?(true)
        case .ended, .cancelled, .failed: hold?(false)
        default: break
        }
    }
}
