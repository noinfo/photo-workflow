import Core
import Ingest
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @State private var picksFolder = false

    var body: some View {
        NavigationStack {
            Group {
                switch model.step {
                case .scanning(let done, let total):
                    ProgressView(value: Double(done), total: Double(max(total, 1))) {
                        Text(total == 0 ? "Looking for photos" : "Looking at photo \(done + 1) of \(total)")
                    }
                    .padding()
                case .review(let review, let free):
                    ReviewForm(review: review, free: free)
                case .finished(let text, _):
                    ContentUnavailableView {
                        Label("Import paused", systemImage: "pause.circle")
                    } description: { Text(text) } actions: { folderButton }
                case .idle, .importing:
                    ContentUnavailableView {
                        Label("Connect your camera or card reader", systemImage: "sdcard")
                    } description: {
                        Text("The import starts by itself. If nothing happens, unlock this device, plug in again, and check "
                            + "that the app is allowed to use the camera in Settings.")
                    } actions: { folderButton }
                }
            }
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.closeImport() } } }
        }
        .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): model.scan(FolderSource(folder))
            case .failure(let error): model.error = message(error)
            }
        }
    }

    private var folderButton: some View {
        Button("Choose a folder instead") { picksFolder = true }.buttonStyle(.bordered)
    }
}

private struct ReviewForm: View {
    @Environment(AppModel.self) private var model
    let review: Review
    let free: Int64
    /// Nil is a new project.
    @State private var projectID: String?
    @State private var name = ""

    var body: some View {
        if review.new.isEmpty {
            ContentUnavailableView(
                "Nothing new", systemImage: "checkmark.circle",
                description: Text(review.alreadyImported.isEmpty
                    ? "There are no photos here." : "All \(review.alreadyImported.count) photo files are already imported.")
            )
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                Text(summary([(review.pairs, "new pairs"), (review.rawOnly.count, "RAW only"), (review.jpegOnly.count, "JPEG only")]))
                    .font(.headline)
                let rest = summary([(review.alreadyImported.count, "files already imported"), (review.ignored, "other files ignored")])
                if !rest.isEmpty { Text(rest).foregroundStyle(.secondary) }
            }
            Section("Add to") {
                Picker("Project", selection: $projectID) {
                    Text("New project").tag(String?.none)
                    ForEach(model.projects) { Text($0.name).tag(String?.some($0.id)) }
                }
                if projectID == nil { TextField("Name", text: $name) }
            }
            Section {
                Text("Needs \(size(review.bytes)) · \(size(free)) free")
                if !fits {
                    Label("There is not enough free space.", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } else if Double(review.bytes) > Double(free) * 0.9 {
                    Label("This fills almost all free space.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            Section {
                Button("Import \(review.new.count) files") {
                    model.runImport(review, projectID: projectID, newName: name.isEmpty ? defaultName : name)
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .disabled(!fits)
            }
            details("Only a RAW", review.rawOnly)
            details("Only a JPEG", review.jpegOnly)
            details("Camera or time not readable", review.unclear)
            details("Already imported", review.alreadyImported)
        }
        .onAppear {
            projectID = review.suggestedProject
            name = defaultName
        }
    }

    @ViewBuilder private func details(_ title: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            DisclosureGroup("\(title) (\(names.count))") {
                ForEach(Array(names.enumerated()), id: \.offset) { Text($0.element).foregroundStyle(.secondary) }
            }
        }
    }

    /// Room for one more copy of the largest file, which exists twice for a moment.
    private var fits: Bool { review.bytes + (review.new.map(\.file.size).max() ?? 0) < free }

    /// The day of the newest photo, in the camera's own time.
    private var defaultName: String {
        var style = Date.FormatStyle(date: .long, time: .omitted)
        style.timeZone = .gmt
        return (review.new.compactMap(\.header.captureDate).max() ?? .now).formatted(style)
    }

    private func summary(_ parts: [(Int, String)]) -> String {
        parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }

    private func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
}

/// The bar at the bottom while photos are copied, and the result afterwards.
struct ImportStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.step {
        case .importing(let progress):
            bar {
                ProgressView(
                    value: Double(progress.jpegs + progress.raws), total: Double(max(progress.jpegTotal + progress.rawTotal, 1))
                ) { Text(progress.text).monospacedDigit() }
                Button("Stop") { model.cancel() }
            }
        case .finished(let text, let isPaused) where !model.showsImport:
            bar {
                Label(text, systemImage: isPaused ? "pause.circle" : "checkmark.circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("OK") { model.closeImport() }
            }
        default:
            if let preparing = model.preparing {
                bar {
                    ProgressView(value: Double(preparing.done), total: Double(preparing.total)) {
                        Text("Preparing photos \(preparing.done)/\(preparing.total)").monospacedDigit()
                    }
                    Button("Stop") { model.shareWork?.cancel() }
                }
            } else if let matching = model.matching {
                ProgressView(value: Double(matching.done), total: Double(matching.total)) {
                    Text("Matching RAWs \(matching.done + 1)/\(matching.total)").font(.footnote).monospacedDigit()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.regularMaterial)
            }
        }
    }

    private func bar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 16, content: content).padding().background(.regularMaterial)
    }
}
