import Core
import SwiftUI

struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: Project?
    @State private var newName = ""
    @State private var deleting: Project?

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], spacing: 16) {
                    ForEach(model.projects) { project in
                        NavigationLink(value: Place.project(project.id)) { ProjectCard(project: project) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") {
                                    newName = project.name
                                    renaming = project
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = project }
                                    .disabled(model.isImporting)
                            }
                    }
                }
                .padding()
            }
            .overlay {
                if model.library == nil, model.error == nil {
                    ProgressView()
                } else if model.projects.isEmpty {
                    ContentUnavailableView(
                        "No photos yet", systemImage: "camera",
                        description: Text("Connect your camera or card reader. The import opens by itself.")
                    )
                }
            }
            .navigationTitle("Pocket Darkroom")
            .toolbar {
                Button("Import", systemImage: "plus") { model.openImport() }
                    .disabled(model.isImporting || model.library == nil)
            }
            .navigationDestination(for: Place.self) { place in
                switch place {
                case .project(let id): PhotoGrid(projectID: id)
                case .photo(let id, let project): PhotoPager(projectID: project, first: id)
                }
            }
        }
        .safeAreaInset(edge: .bottom) { ImportStatus() }
        .sheet(isPresented: $model.showsImport, onDismiss: { if !model.isImporting { model.closeImport() } }) { ImportSheet() }
        .sheet(item: $model.sharedFiles) { ShareSheet(files: $0).presentationDetents([.medium, .large]) }
        .alert("Rename project", isPresented: isSet($renaming), presenting: renaming) { project in
            TextField("Name", text: $newName)
            Button("Rename") { Task { await model.rename(project, to: newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete this project?", isPresented: isSet($deleting), presenting: deleting) { project in
            Button("Delete", role: .destructive) { Task { await model.delete(project) } }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text("The app's copies of all \(project.photoCount) photos in “\(project.name)” are deleted. "
                + "This cannot be undone. Your camera and card are not touched.")
        }
        .alert("Something went wrong", isPresented: isSet($model.error), presenting: model.error) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }

    private func isSet<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }
}

private struct ProjectCard: View {
    @Environment(AppModel.self) private var model
    let project: Project
    @State private var cover: Photo?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PhotoImage(asset: cover?.jpeg ?? cover?.raw)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
            Text(project.name).font(.headline).lineLimit(1)
            Text("\(project.photoCount) photos").font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .task(id: project.photoCount) {
            guard let library = model.library else { return }
            cover = try? await offMain { try library.photos(in: project.id).first }
        }
    }
}
