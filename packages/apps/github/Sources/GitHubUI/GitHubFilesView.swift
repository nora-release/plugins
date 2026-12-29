import CodeKit
import GitHubCore
import NoraUI
import SwiftUI
import ThemeKit

struct GitHubFilesView: View {
    let service: GitHubService
    @State private var selectedPath: String?
    @State private var layout = CodeDiffLayout.unified
    @State private var contentHeight: CGFloat = 0
    @State private var fullPatch: String?
    @State private var loadingPatch = false
    @State private var patchError: String?
    @State private var patchRequest = UUID()
    private var files: [GitHubValue] { service.sections[.files]?.items ?? [] }
    private var selected: GitHubValue? { files.first { $0["filename"].text == selectedPath } ?? files.first }

    var body: some View {
        HStack(spacing: 0) {
            DraggablePanel(defaultSize: 240, placement: .left, min: 160, max: 400, expandable: false) { list }
            GeometryReader { geometry in detail(height: geometry.size.height) }
        }
        .task(id: selected?["filename"].text) {
            let request = UUID(); patchRequest = request
            contentHeight = 0; fullPatch = nil; patchError = nil; loadingPatch = false
            guard let file = selected, file["patch"].text.isEmpty else { return }
            loadingPatch = true
            defer { if patchRequest == request { loadingPatch = false } }
            do {
                let raw = try await service.pullRequestDiff(), path = file["filename"].text
                let parsed = await Task.detached(priority: .userInitiated) { GitHubPatch.file(path, in: raw) }.value
                try Task.checkCancellation()
                guard patchRequest == request else { return }
                fullPatch = parsed
            } catch is CancellationError {} catch { if patchRequest == request { patchError = error.localizedDescription } }
        }
    }
    private func displayPatch(_ file: GitHubValue) -> String { file["patch"].string ?? fullPatch ?? "" }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(files, id: \.self) { file in
                    let path = file["filename"].text as NSString, folder = path.deletingLastPathComponent
                    ListRow(
                        ListItem(
                            label: path.lastPathComponent, description: folder.isEmpty ? nil : folder,
                            avatar: AnyView(FileTypeIcon(filename: path.lastPathComponent, size: 18)), extra: changes(of: file),
                            onClick: { _ in selectedPath = path as String }
                        ),
                        active: selected?["filename"] == file["filename"], compact: true
                    )
                    .tooltip(path as String)
                }
                if service.sections[.files]?.loading == true { GitHubSkeleton(rows: 5, sidebar: true) }
                GitHubSectionError(service: service, section: .files)
            }.padding(8)
        }
    }

    private func changes(of file: GitHubValue) -> String {
        [file["additions"].int.map { "+\($0)" }, file["deletions"].int.map { "−\($0)" }].compactMap(\.self).joined(separator: " ")
    }

    @ViewBuilder private func detail(height: CGFloat) -> some View {
        if let file = selected {
            VStack(spacing: 0) {
                fileHeader(file)
                Divider()
                if loadingPatch {
                    GitHubSkeleton(rows: 2)
                } else if let patchError {
                    GitHubFailure(message: patchError).padding(16)
                } else if displayPatch(file).isEmpty {
                    Empty(GHL("No text changes are available for this file."), icon: GitHubIcons.files).frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    GitHubDiff(patch: displayPatch(file), fileName: file["filename"].text, layout: layout) { contentHeight = $0 }
                        .frame(height: min(max(66, contentHeight + 8), max(66, height - 74)))
                }
            }
            .githubOutline()
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else if service.sections[.files]?.loading == true {
            GitHubSkeleton(rows: 3)
        } else {
            Empty(GHL("No changed files."), icon: GitHubIcons.files).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func fileHeader(_ file: GitHubValue) -> some View {
        HStack(spacing: 9) {
            FileTypeIcon(filename: file["filename"].text, size: 18)
            Text(file["filename"].text).font(.app(size: 12, weight: .medium, design: .monospaced))
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer(minLength: 8)
            GitHubChangeCount(item: file)
            Segmented(
                options: [
                    SegmentedOption(value: CodeDiffLayout.unified, icon: .layoutTop, title: GHL("Unified diff")),
                    SegmentedOption(value: CodeDiffLayout.split, icon: .layout2Column, title: GHL("Split diff")),
                ],
                value: $layout, size: .small
            )
            CopyButton(content: displayPatch(file), title: GHL("Copy diff"), size: .small)
        }
        .padding(.leading, 12).padding(.trailing, 8).frame(height: 44)
    }
}

/// A file's changes, scrolled in the room they are given.
struct GitHubDiff: NSViewControllerRepresentable {
    let patch: String
    let fileName: String
    let layout: CodeDiffLayout
    var onContentHeightChange: @MainActor (CGFloat) -> Void = { _ in }

    @MainActor final class Coordinator {
        var report: @MainActor (CGFloat) -> Void = { _ in }
        var active = true
        var height: CGFloat?
        func reportHeight(_ value: CGFloat) {
            guard value != height else { return }
            height = value
            Task { @MainActor [weak self] in
                guard let self, active, height == value else { return }
                report(value)
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSViewController(context: Context) -> CodeDiffViewController {
        let controller = CodeDiffViewController()
        controller.backgroundColor = .clear
        context.coordinator.report = onContentHeightChange
        controller.onContentHeightChange = { [weak coordinator = context.coordinator] in coordinator?.reportHeight($0) }
        return controller
    }
    func updateNSViewController(_ controller: CodeDiffViewController, context: Context) {
        context.coordinator.report = onContentHeightChange
        controller.configure(patch: patch, layout: layout, showsFileHeaders: false, fileName: fileName)
    }
    static func dismantleNSViewController(_ controller: CodeDiffViewController, coordinator: Coordinator) {
        coordinator.active = false; controller.onContentHeightChange = nil; controller.invalidate()
    }
}
