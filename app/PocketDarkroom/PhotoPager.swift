import Core
import CoreImage
import ImageIO
import SwiftUI

/// One photo at a time, with the others a swipe away.
struct PhotoPager: View {
    @Environment(AppModel.self) private var model
    let projectID: String
    @State private var current: String?
    @State private var photos: [Photo] = []
    @State private var showsCamera = false
    /// Nil while not editing.
    @State private var edits: Edits?
    @State private var edited: UIImage?
    /// The whole photo with its other edits, for cropping.
    @State private var whole: UIImage?
    /// Nil while not cropping.
    @State private var cropShape: CropShape?
    @State private var isPicking = false
    /// Set after a tap on a spot that the eyedropper cannot use.
    @State private var pickedInVain = false

    init(projectID: String, first: String) {
        self.projectID = projectID
        _current = State(initialValue: first)
    }

    private var photo: Photo? { photos.first { $0.id == current } }

    var body: some View {
        Group {
            // Only with its photos, because the scroll view cannot start at one that is not there yet.
            if photos.isEmpty { Color.clear } else { pages }
        }
        .background(Color(.systemBackground))
        .navigationTitle(photo?.name.uppercased() ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Share", systemImage: "square.and.arrow.up") { if let photo { model.share([photo]) } }
                .disabled(photo == nil || edits != nil || model.preparing != nil)
            Button(edits == nil ? "Edit" : "Done") {
                if edits == nil, let photo, let raw = photo.raw {
                    model.beforeEditing = (raw, photo.edits)
                    edits = photo.edits
                } else {
                    model.beforeEditing = nil
                    edits = nil
                }
            }
                .disabled(photo?.raw == nil)
            Toggle("Show camera JPEG", systemImage: "camera", isOn: $showsCamera)
                .disabled(photo?.raw == nil || photo?.jpeg == nil)
        }
        .safeAreaInset(edge: .bottom) {
            if let edits, let raw = photo?.raw {
                EditPanel(edits: Binding { self.edits ?? edits } set: { self.edits = $0 }, isPicking: $isPicking,
                          cropShape: $cropShape, photoAspect: aspect) {
                    model.save($0, ofRAW: raw)
                }
            }
        }
        .task(id: shown) { await showEdits() }
        .onChange(of: isPicking) { if !isPicking { pickedInVain = false } }
        // Nothing may hold up the sliders.
        .onChange(of: edits == nil) {
            isPicking = false
            cropShape = nil
            if edits == nil { model.matchAll(in: projectID) } else { model.pauseMatching() }
        }
        .task(id: model.revision) {
            guard let library = model.library else { return }
            let id = projectID
            do { photos = try await offMain { try library.photos(in: id) } } catch { model.error = message(error) }
        }
        .task(id: [current, "\(photos.isEmpty)", "\(edits == nil)"]) { await prepareNext() }
    }

    private var aspect: Double { photo?.fullAspect ?? 1.5 }

    private struct Shown: Equatable { let edits: Edits, isWhole: Bool }

    /// What to develop while editing. Dragging the crop does not change it.
    private var shown: Shown? {
        guard var edits else { return nil }
        if cropShape != nil { edits.crop = Crop() }
        return Shown(edits: edits, isWhole: cropShape != nil)
    }

    private func showEdits() async {
        guard let shown, let photo, let raw = photo.raw, let library = model.library else {
            edited = nil
            whole = nil
            return
        }
        do {
            let image = try await Matcher.shared.show(raw, matchedTo: photo.jpeg, edits: shown.edits, in: library)
            // Also if the slider has moved on, or nothing would change until it rests.
            guard edits != nil, (cropShape != nil) == shown.isWhole else { return }
            if shown.isWhole { whole = UIImage(cgImage: image) } else { (edited, whole) = (UIImage(cgImage: image), nil) }
        } catch is CancellationError {
        } catch {
            model.beforeEditing = nil
            self.edits = nil
            model.error = "This photo cannot be edited. \(reason(error))"
        }
    }

    private func neutralize(_ spot: CGPoint) {
        isPicking = false
        guard let edits, let photo, let raw = photo.raw, let library = model.library else { return }
        Task {
            do {
                let balanced = try await Matcher.shared.neutralize(spot, raw, matchedTo: photo.jpeg, edits: edits, in: library)
                // Not if a slider was moved or editing ended meanwhile.
                guard self.edits == edits else { return }
                guard let balanced else {
                    pickedInVain = true
                    isPicking = true
                    return
                }
                self.edits = balanced
                model.save(balanced, ofRAW: raw)
            } catch { model.error = message(error) }
        }
    }

    /// So that the next swipe does not have to wait. The photo on screen always goes first.
    private func prepareNext() async {
        guard edits == nil, let library = model.library, let index = photos.firstIndex(where: { $0.id == current }) else { return }
        for photo in photos[index...].prefix(2) {
            guard let raw = photo.raw, !Task.isCancelled else { continue }
            _ = try? await Matcher.shared.develop(raw, matchedTo: photo.jpeg, edits: photo.edits, in: library)
        }
    }

    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(photos) { photo in
                    PhotoPage(photo: photo, isCurrent: photo.id == current, showsCamera: showsCamera,
                              edited: photo.id == current ? edited : nil,
                              pick: isPicking && photo.id == current ? { neutralize($0) } : nil,
                              pickedInVain: pickedInVain)
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollDisabled(edits != nil)
        .scrollIndicators(.hidden)
        .overlay {
            if let whole, let edits, let raw = photo?.raw {
                CropView(
                    image: whole, crop: Binding { self.edits?.crop ?? edits.crop } set: { self.edits?.crop = $0 },
                    keepsShape: cropShape != .free, photoAspect: aspect
                ) { if let edits = self.edits { model.save(edits, ofRAW: raw) } }
            }
        }
    }
}

private struct PhotoPage: View {
    @Environment(AppModel.self) private var model
    let photo: Photo
    let isCurrent: Bool
    let showsCamera: Bool
    /// The newest state while editing.
    let edited: UIImage?
    /// Takes the spot that is tapped, from 0 to 1. Nil while none is looked for.
    let pick: ((CGPoint) -> Void)?
    let pickedInVain: Bool
    @State private var camera: UIImage?
    @State private var cameraCrop: Crop?
    @State private var developed: UIImage?
    @State private var problem: String?
    @State private var isHolding = false

    private struct Work: Equatable {
        let raw: String?, jpeg: String?, edits: Edits, isCurrent: Bool, returns: Int
    }

    private var comparing: Bool { (isHolding || showsCamera) && camera != nil }

    private var caption: String {
        if photo.raw == nil { return "JPEG only" }
        if pick != nil { return pickedInVain ? "Already neutral or too bright · tap another spot" : "Tap something white or gray" }
        if let problem { return problem }
        if comparing, developed != nil { return "Camera JPEG" }
        let suffix = photo.edits == Edits() ? "" : ", edited"
        if photo.jpeg == nil { return developed == nil ? "Developing the RAW…" : "RAW without a JPEG to match" + suffix }
        return developed == nil ? "Camera JPEG · matching the RAW…" : "RAW, matched\(suffix) · hold to compare"
    }

    var body: some View {
        ZStack {
            if let image = comparing ? camera : edited ?? developed ?? camera {
                Image(uiImage: image).resizable().scaledToFit().overlay {
                    if let pick {
                        GeometryReader { area in
                            Color.clear.contentShape(.rect).onTapGesture {
                                pick(CGPoint(x: $0.x / area.size.width, y: $0.y / area.size.height))
                            }
                        }
                    }
                }
            } else if problem == nil {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(HoldGesture(isHolding: $isHolding))
        .overlay(alignment: .bottom) {
            Text(caption)
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: .capsule)
                .padding()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(photo.name), \(caption)")
        .accessibilityAddTraits(.isImage)
        // Also after a return to the app, because leaving it stops the work.
        .task(id: Work(
            raw: photo.raw?.id, jpeg: photo.jpeg?.id, edits: photo.edits, isCurrent: isCurrent, returns: model.returns
        )) { await load() }
        // The stack keeps pages that were left, and a hundred open photos would not fit in memory.
        .onDisappear {
            camera = nil
            developed = nil
        }
    }

    private func load() async {
        guard let library = model.library else { return }
        problem = nil
        // Cropped like the RAW, so that the two can be compared.
        let crop = photo.edits.crop
        if camera == nil || cameraCrop != crop, let jpeg = photo.jpeg {
            let file = library.original(jpeg)
            let image = try? await offMain { picture(file, crop) }
            guard !Task.isCancelled else { return }
            (camera, cameraCrop) = (image, crop)
            if image == nil { problem = "The JPEG could not be opened." }
        }
        guard let raw = photo.raw else { return }
        do {
            let file = library.preview(ofRAW: raw, matchedTo: photo.jpeg, edits: photo.edits)
            // The neighbors only show what is already finished.
            if isCurrent {
                _ = try await Matcher.shared.develop(raw, matchedTo: photo.jpeg, edits: photo.edits, in: library)
            }
            let image = try await offMain { FileManager.default.fileExists(atPath: file.path) ? picture(file) : nil }
            guard !Task.isCancelled else { return }
            developed = image
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            problem = "The RAW could not be developed: \(reason(error))"
        }
    }
}

/// The match explains itself in its description, system errors do not.
private func reason(_ error: any Error) -> String {
    error is any CustomNSError || error is CocoaError ? error.localizedDescription : "\(error)"
}

/// UIKit's long press, because SwiftUI's stops the scroll view from swiping.
private struct HoldGesture: UIGestureRecognizerRepresentable {
    @Binding var isHolding: Bool

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.2
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: isHolding = true
        case .ended, .cancelled, .failed: isHolding = false
        default: break
        }
    }
}

/// Reads an image at preview size, ready to show.
private func picture(_ url: URL, _ crop: Crop = Crop()) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: Matcher.longEdge, kCGImageSourceShouldCacheImmediately: true,
    ] as CFDictionary) else { return nil }
    guard crop != Crop() else { return UIImage(cgImage: image) }
    let cropped = CIImage(cgImage: image).cropped(crop)
    return CIContext(options: [.cacheIntermediates: false]).createCGImage(
        cropped, from: cropped.extent, format: .RGBA8, colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
    ).map { UIImage(cgImage: $0) }
}
