import Core
import SwiftUI

struct PhotoGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let projectID: String
    @State private var photos: [Photo] = []
    @State private var width = 0.0
    @State private var showsAttention = false
    /// Nil while not selecting.
    @State private var selection: Set<String>?

    private var visible: [Photo] { showsAttention && !model.isImporting ? attention : photos }
    private var attention: [Photo] { photos.filter { $0.confidence == .ambiguous || $0.confidence == .unpaired } }

    var body: some View {
        ScrollView {
            // While RAWs are still being copied, every photo would look incomplete.
            if !attention.isEmpty, !model.isImporting {
                Picker("Show", selection: $showsAttention) {
                    Text("All \(photos.count)").tag(false)
                    Text("Not paired \(attention.count)").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }
            // Nothing before the width is known.
            let shown = width > 0 ? visible : [], spacing = 2.0
            LazyVStack(alignment: .leading, spacing: spacing) {
                ForEach(galleryRows(
                    aspects: shown.map(shape), width: width, height: sizeClass == .compact ? 130 : 190, spacing: spacing
                ), id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(shown[row.photos]) { photo in
                            tile(photo).frame(width: shape(photo) * row.height, height: row.height)
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(model.projects.first { $0.id == projectID }?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let selection {
                Button("Select all") { self.selection = Set(visible.map(\.id)) }
                ShareMenu(title: "Share \(selection.count)") {
                    self.selection = nil
                    return photos.filter { selection.contains($0.id) }
                }
                .labelStyle(.titleOnly)
                .disabled(selection.isEmpty)
                Button("Cancel") { self.selection = nil }
            } else {
                Button("Select") { selection = [] }.disabled(photos.isEmpty)
            }
        }
        .onAppear { model.matchAll(in: projectID) }
        .task(id: model.revision) {
            guard let library = model.library else { return }
            let id = projectID
            do {
                photos = try await offMain { try library.photos(in: id) }
                if try await offMain({ try library.measureShapes(in: id, imageAspect) }) {
                    photos = try await offMain { try library.photos(in: id) }
                }
            } catch { model.error = message(error) }
            if attention.isEmpty { showsAttention = false }
        }
    }

    /// The usual shape until the photo is measured.
    private func shape(_ photo: Photo) -> Double { photo.aspect ?? 1.5 }

    @ViewBuilder private func tile(_ photo: Photo) -> some View {
        if let selection {
            let isSelected = selection.contains(photo.id)
            Button { self.selection?.formSymmetricDifference([photo.id]) } label: {
                PhotoTile(photo: photo, isSelected: isSelected)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            NavigationLink(value: Place.photo(photo.id, project: projectID)) { PhotoTile(photo: photo) }
                .buttonStyle(.plain)
        }
    }
}

private struct PhotoTile: View {
    let photo: Photo
    /// Nil while not selecting.
    var isSelected: Bool?

    private var badge: String { photo.raw == nil ? "J" : photo.jpeg == nil ? "R" : "R/J" }

    private var label: String {
        let kind = photo.raw == nil ? "JPEG only" : photo.jpeg == nil ? "RAW only" : "RAW and JPEG"
        return "\(photo.name), \(kind)" + (photo.confidence == .ambiguous ? ", partner unclear" : "")
    }

    var body: some View {
        PhotoImage(photo: photo)
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 2) {
                    if photo.confidence == .ambiguous { Image(systemName: "exclamationmark.triangle.fill") }
                    Text(badge)
                }
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.6), in: .capsule)
                .padding(4)
            }
            .overlay(alignment: .topTrailing) {
                if let isSelected {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
                        .shadow(radius: 2)
                        .padding(6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isImage)
    }
}

/// A preview that fills its space, with the edits if there are any.
struct PhotoImage: View {
    @Environment(AppModel.self) private var model
    let photo: Photo?
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .contentShape(.rect)
            .task(id: photo) { await load() }
    }

    private func load() async {
        guard let photo, let asset = photo.jpeg ?? photo.raw, let library = model.library else { return }
        guard let raw = photo.raw, photo.edits != Edits() else {
            let original = await Thumbnails.shared.image(asset, in: library)
            if !Task.isCancelled { image = original }
            return
        }
        let preview = library.preview(ofRAW: raw, matchedTo: photo.jpeg, edits: photo.edits)
        var edited = await Thumbnails.shared.edited(preview)
        if edited == nil {
            // Usually it was developed while the photo was open. If not, the last image stays until it is.
            if image == nil { image = await Thumbnails.shared.image(asset, in: library) }
            _ = try? await Matcher.shared.develop(raw, matchedTo: photo.jpeg, edits: photo.edits, in: library)
            edited = await Thumbnails.shared.edited(preview)
        }
        if let edited, !Task.isCancelled { image = edited }
    }
}
