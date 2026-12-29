import SwiftUI
import UIKit

@main
struct DeviceSpikeApp: App {
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup { TestView() }
            // Shows in the log what a running copy did while the app was away.
            .onChange(of: phase) { _, new in Log.shared.add("App is now \(new)") }
    }
}

struct TestView: View {
    @ObservedObject private var log = Log.shared
    @StateObject private var camera = CameraTest()
    @StateObject private var folder = FolderTest()
    @StateObject private var speedTest = MatchTest()
    @State private var isPicking = false
    @State private var isDeleting = false

    private var isBusy: Bool { camera.isFetching || folder.isBusy || speedTest.isBusy }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(camera.files.isEmpty
                        ? "Nothing found yet. Plug in the camera or the card reader."
                        : "\(camera.files.count) files found")
                    Button("Fetch 10 files") { camera.fetch(10) }.disabled(camera.files.isEmpty || isBusy)
                    Button("Fetch all photos") { camera.fetch(.max) }.disabled(camera.files.isEmpty || isBusy)
                } header: { Text("1. Plugged-in camera or card") }

                Section {
                    Button("Pick the DCIM folder") { isPicking = true }.disabled(isBusy)
                    Button("List it again") { folder.list() }.disabled(!folder.hasBookmark || isBusy)
                    Button("Copy 10 files") { folder.copy(10) }.disabled(!folder.hasBookmark || isBusy)
                    Button("Copy all photos") { folder.copy(.max) }.disabled(!folder.hasBookmark || isBusy)
                    Button("Compare copies with this folder") { folder.compareCopies() }
                        .disabled(!folder.hasBookmark || isBusy)
                } header: { Text("2. Folder picker") }

                Section {
                    Button("Match up to 5 pairs") { speedTest.measure(5) }.disabled(isBusy)
                } header: { Text("3. Match speed") }

                Section {
                    ForEach(Array(log.lines.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                } header: { Text("Log, newest first") }
            }
            .navigationTitle("Device test")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { ShareLink("Share the log", item: Log.file) }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Delete copies", role: .destructive) { isDeleting = true }.disabled(isBusy)
                }
            }
        }
        .overlay(alignment: .bottom) { if isBusy { ProgressView("Working").padding().background(.regularMaterial) } }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                folder.remember(url)
                folder.list()
            case .failure(let error): log.add("Picking failed", error)
            }
        }
        .confirmationDialog("Delete the copies in this app? The card is not touched.", isPresented: $isDeleting,
                            titleVisibility: .visible) {
            Button("Delete copies", role: .destructive) {
                do {
                    try FileManager.default.removeItem(at: Log.photos)
                    log.add("Copies deleted")
                } catch { log.add("Nothing deleted", error) }
            }
        }
        .onAppear {
            guard log.lines.isEmpty else { return }
            log.add("\(UIDevice.current.model), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
            camera.start()
        }
    }
}
