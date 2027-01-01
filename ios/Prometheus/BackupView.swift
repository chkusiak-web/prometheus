import SwiftUI
import UniformTypeIdentifiers

private struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BackupError.invalid }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Everything in the app as one file: save a copy, or load one back.
struct BackupPage: View {
    @Binding var toast: JournalToast?
    /// The app's data was replaced.
    let changed: () -> Void
    @State private var stored: BackupSnapshot?
    /// A file you picked, waiting for your yes.
    @State private var candidate: BackupSnapshot?
    @State private var importing = false
    @State private var exporting = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if let candidate {
                        Text(stored == nil ? "Load this backup?" : "This replaces everything in the app.")
                            .font(.journal15(700)).foregroundStyle(Journal.pillar("body")).frame(minHeight: 44)
                        counts(candidate)
                    } else if let stored {
                        counts(stored)
                    } else {
                        Text("Nothing saved yet. Load a Prometheus backup to start from it.")
                            .font(.journal15()).lineSpacing(4).foregroundStyle(Journal.text).padding(.top, 12)
                    }
                    if let problem { Text(problem).font(.journal15()).foregroundStyle(Journal.pillar("body")).padding(.top, 18) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 10) {
                if let candidate {
                    JournalPill(text: "Keep what I have") { withAnimation(.smooth(duration: 0.3)) { self.candidate = nil } }
                    Spacer(minLength: 0)
                    JournalRound(label: "Load this backup", icon: .symbol("checkmark"), size: 72) { load(candidate) }
                } else {
                    JournalPill(text: "Load a backup") { problem = nil; importing = true }
                    Spacer(minLength: 0)
                    if stored != nil { JournalPill(text: "Save a backup") { problem = nil; exporting = true } }
                }
            }
            .frame(minHeight: 72).padding(.top, 12).padding(.bottom, 14)
        }
        .task { await read() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let incoming = try BackupSnapshot(data: Data(contentsOf: url))
                if incoming.data == stored?.data { problem = "That’s what the app already has." } else {
                    toast = nil
                    withAnimation(.smooth(duration: 0.3)) { candidate = incoming }
                }
            } catch { problem = "That file couldn’t be loaded. \(error.localizedDescription)" }
        }
        .fileExporter(isPresented: $exporting, document: stored.map { BackupDocument(data: $0.data) },
                      contentType: .json, defaultFilename: "prometheus-backup") { result in
            if case .failure(let error) = result { problem = "The backup couldn’t be saved. \(error.localizedDescription)" }
        }
    }

    private func read() async {
        do { stored = try BackupStorage.appStorage().load() } catch { problem = "The app’s data couldn’t be read. \(error.localizedDescription)" }
    }

    private func counts(_ backup: BackupSnapshot) -> some View {
        ForEach(backup.counts.filter { $0.count > 0 }, id: \.label) { entry in
            HStack {
                Text(entry.label)
                Spacer(minLength: 12)
                Text(entry.count.formatted()).fontWeight(.bold).monospacedDigit()
            }
            .font(.journal15()).frame(minHeight: 44)
            .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
            .accessibilityElement(children: .combine)
        }
    }

    private func load(_ backup: BackupSnapshot) {
        let before = stored
        guard write(backup) else { return }
        withAnimation(.smooth(duration: 0.3)) { candidate = nil }
        if let before { toast = JournalToast(text: "Backup loaded") { _ = write(before) } }
    }

    private func write(_ backup: BackupSnapshot) -> Bool {
        do {
            try BackupStorage.appStorage().save(backup)
            stored = backup
            changed()
            return true
        } catch {
            problem = "The backup couldn’t be loaded. \(error.localizedDescription)"
            return false
        }
    }
}
