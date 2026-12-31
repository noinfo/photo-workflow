import Core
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
    /// Nil while not zoomed in.
    @State private var look: Look?
    /// What `look` shows, from all pixels of the RAW.
    @State private var detail: (sharp: Detail, crop: Crop)?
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
        // What is on screen first. While a slider moves, the rest of the photo waits for it to stop.
        .task(id: Wanted(shown: shown, photo: current, saved: edits == nil ? photo?.edits : nil, look: look)) {
            await showDetail()
            // The sharp part covers the screen, so the rest can wait until the slider really rests. Developing it makes the
            // next change of the sharp part slower.
            if look != nil, edits != nil, cropShape == nil,
               (try? await Task.sleep(for: .milliseconds(500))) == nil { return }
            await showEdits()
        }
        .onChange(of: current) {
            look = nil
            detail = nil
        }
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

    private struct Wanted: Equatable { let shown: Shown?, photo: String?, saved: Edits?, look: Look? }

    /// Not after the crop has changed, because then it belongs somewhere else.
    private var fittingDetail: Detail? {
        guard let detail, let photo, detail.crop == (edits ?? photo.edits).crop else { return nil }
        return detail.sharp
    }

    private func showDetail() async {
        guard let look, cropShape == nil, let photo, let raw = photo.raw, let library = model.library else {
            detail = nil
            return
        }
        let edits = edits ?? photo.edits
        // If it fails, the photo just stays less sharp.
        guard let image = try? await Matcher.shared.detail(raw, matchedTo: photo.jpeg, edits: edits, look: look, in: library),
              photo.id == current, self.look != nil, cropShape == nil
        else { return }
        detail = (Detail(image: UIImage(cgImage: image), part: look.part), edits.crop)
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
                    PhotoPage(photo: photo, isCurrent: photo.id == current, isEditing: edits != nil, showsCamera: showsCamera,
                              edited: photo.id == current ? edited : nil,
                              detail: photo.id == current ? fittingDetail : nil,
                              look: photo.id == current ? $look : .constant(nil),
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
    let isEditing: Bool
    let showsCamera: Bool
    /// The newest state while editing.
    let edited: UIImage?
    let detail: Detail?
    @Binding var look: Look?
    /// Takes the spot that is tapped, from 0 to 1. Nil while none is looked for.
    let pick: ((CGPoint) -> Void)?
    let pickedInVain: Bool
    @State private var camera: UIImage?
    @State private var cameraCrop: Crop?
    @State private var cameraDetail: Detail?
    @State private var developed: UIImage?
    @State private var problem: String?
    @State private var isHolding = false

    private struct Work: Equatable {
        let raw: String?, jpeg: String?, edits: Edits, isCurrent: Bool, returns: Int
    }

    private struct CameraWork: Equatable { let look: Look?, crop: Crop }

    private var comparing: Bool { (isHolding || showsCamera || photo.raw == nil) && camera != nil }

    /// Whether what is on screen has all pixels. Nil if the photo is not zoomed in.
    private var isFullSize: Bool? { look.map { (comparing ? cameraDetail : detail)?.part == $0.part } }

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
                ZoomView(
                    image: image, detail: comparing ? cameraDetail : detail, isCurrent: isCurrent, isEditing: isEditing, pick: pick,
                    isHolding: $isHolding
                ) { look = $0 }
            } else if problem == nil {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                if isFullSize == false { ProgressView().controlSize(.small) }
                Text(isFullSize.map { ($0 ? "Full size · " : "Preview · ") + caption } ?? caption)
            }
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: .capsule)
                .padding()
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(photo.name), \(caption)")
        .accessibilityAddTraits(.isImage)
        .task(id: CameraWork(look: comparing ? look : nil, crop: photo.edits.crop)) {
            cameraDetail = nil
            guard comparing, let look, let jpeg = photo.jpeg, let library = model.library,
                  let image = try? await Matcher.shared.detail(ofCamera: jpeg, crop: photo.edits.crop, look: look, in: library),
                  !Task.isCancelled
            else { return }
            cameraDetail = Detail(image: UIImage(cgImage: image), part: look.part)
        }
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

/// Reads an image at preview size, ready to show.
private func picture(_ url: URL, _ crop: Crop = Crop()) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: Matcher.longEdge, kCGImageSourceShouldCacheImmediately: true,
    ] as CFDictionary)?.cropped(crop).map { UIImage(cgImage: $0) }
}
