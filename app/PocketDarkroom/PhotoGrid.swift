import Core
import SwiftUI

struct PhotoGrid: View {
    @Environment(AppModel.self) private var model
    let projectID: String
    @State private var photos: [Photo] = []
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 2)], spacing: 2) {
                ForEach(visible) { photo in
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
        }
        .navigationTitle(model.projects.first { $0.id == projectID }?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let selection {
                Button("Select all") { self.selection = Set(visible.map(\.id)) }
                Button("Share \(selection.count)") {
                    model.share(photos.filter { selection.contains($0.id) })
                    self.selection = nil
                }
                .disabled(selection.isEmpty || model.preparing != nil)
                Button("Cancel") { self.selection = nil }
            } else {
                Button("Select") { selection = [] }.disabled(photos.isEmpty)
            }
        }
        .onAppear { model.matchAll(in: projectID) }
        .task(id: model.revision) {
            guard let library = model.library else { return }
            let id = projectID
            do { photos = try await offMain { try library.photos(in: id) } } catch { model.error = message(error) }
            if attention.isEmpty { showsAttention = false }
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
        PhotoImage(asset: photo.jpeg ?? photo.raw)
            .aspectRatio(1, contentMode: .fit)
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

/// A preview that fills its space.
struct PhotoImage: View {
    @Environment(AppModel.self) private var model
    let asset: Asset?
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .contentShape(.rect)
            .task(id: asset?.id) {
                guard let asset, let library = model.library else { return }
                image = await Thumbnails.shared.image(asset, in: library)
            }
    }
}
