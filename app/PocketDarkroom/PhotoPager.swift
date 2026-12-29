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
            Toggle("Show camera JPEG", systemImage: "camera", isOn: $showsCamera)
                .disabled(photo?.raw == nil || photo?.jpeg == nil)
        }
        .task(id: model.revision) {
            guard let library = model.library else { return }
            let id = projectID
            do { photos = try await offMain { try library.photos(in: id) } } catch { model.error = message(error) }
        }
        .task(id: [current, "\(photos.isEmpty)"]) { await prepareNext() }
    }

    /// So that the next swipe does not have to wait. The photo on screen always goes first.
    private func prepareNext() async {
        guard let library = model.library, let index = photos.firstIndex(where: { $0.id == current }) else { return }
        for photo in photos[index...].prefix(2) {
            guard let raw = photo.raw, !Task.isCancelled else { continue }
            _ = try? await Matcher.shared.develop(raw, matchedTo: photo.jpeg, in: library)
        }
    }

    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(photos) { photo in
                    PhotoPage(photo: photo, isCurrent: photo.id == current, showsCamera: showsCamera)
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
    }
}

private struct PhotoPage: View {
    @Environment(AppModel.self) private var model
    let photo: Photo
    let isCurrent: Bool
    let showsCamera: Bool
    @State private var camera: UIImage?
    @State private var developed: UIImage?
    @State private var problem: String?
    @State private var isHolding = false

    private struct Work: Equatable {
        let raw: String?, jpeg: String?, isCurrent: Bool
    }

    private var comparing: Bool { (isHolding || showsCamera) && camera != nil }

    private var caption: String {
        if photo.raw == nil { return "JPEG only" }
        if let problem { return problem }
        if comparing, developed != nil { return "Camera JPEG" }
        if photo.jpeg == nil { return developed == nil ? "Developing the RAW…" : "RAW without a JPEG to match" }
        return developed == nil ? "Camera JPEG · matching the RAW…" : "RAW, matched · hold to compare"
    }

    var body: some View {
        ZStack {
            if let image = comparing ? camera : developed ?? camera {
                Image(uiImage: image).resizable().scaledToFit()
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
        .task(id: Work(raw: photo.raw?.id, jpeg: photo.jpeg?.id, isCurrent: isCurrent)) { await load() }
        // The stack keeps pages that were left, and a hundred open photos would not fit in memory.
        .onDisappear {
            camera = nil
            developed = nil
        }
    }

    private func load() async {
        guard let library = model.library else { return }
        problem = nil
        if camera == nil, let jpeg = photo.jpeg {
            let file = library.original(jpeg)
            let image = try? await offMain { picture(file) }
            guard !Task.isCancelled else { return }
            camera = image
            if image == nil { problem = "The JPEG could not be opened." }
        }
        guard let raw = photo.raw else { return }
        do {
            let file = library.preview(ofRAW: raw, matchedTo: photo.jpeg)
            // The neighbors only show what is already finished.
            if isCurrent { _ = try await Matcher.shared.develop(raw, matchedTo: photo.jpeg, in: library) }
            let image = try await offMain { FileManager.default.fileExists(atPath: file.path) ? picture(file) : nil }
            guard !Task.isCancelled else { return }
            developed = image
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            // The match explains itself in its description, system errors do not.
            let reason = error is any CustomNSError || error is CocoaError ? error.localizedDescription : "\(error)"
            problem = "The RAW could not be developed: \(reason)"
        }
    }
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
private func picture(_ url: URL) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: Matcher.longEdge, kCGImageSourceShouldCacheImmediately: true,
    ] as CFDictionary).map { UIImage(cgImage: $0) }
}
