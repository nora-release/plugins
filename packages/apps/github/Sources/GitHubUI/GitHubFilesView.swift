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
            DraggablePanel(defaultSize: 260, placement: .left, min: 180, max: 420, expandable: false) { list }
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

    /// The files by folder, each folder where its first file is.
    private var folders: [(path: String, files: [GitHubValue])] {
        var order: [String] = [], files: [String: [GitHubValue]] = [:]
        for file in self.files {
            let folder = (file["filename"].text as NSString).deletingLastPathComponent
            if files[folder] == nil { order.append(folder) }
            files[folder, default: []].append(file)
        }
        return order.map { ($0, files[$0] ?? []) }
    }

    private var list: some View {
        ScrollArea(scrollFade: .vertical) {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(folders, id: \.path) { folder in
                    Text(verbatim: folder.path.isEmpty ? "/" : folder.path)
                        .font(.app(size: 12)).foregroundStyle(.textTertiary).lineLimit(1).truncationMode(.head)
                        .padding(.horizontal, 8).padding(.top, 8).frame(height: 28)
                        .tooltip(folder.path)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(folder.files, id: \.self, content: row)
                }
                if service.sections[.files]?.loading == true { GitHubSkeletonRows(rows: 5, height: 30).padding(.horizontal, 8) }
                GitHubSectionError(service: service, section: .files)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.bottom, 16)
        }
    }

    private func row(_ file: GitHubValue) -> some View {
        let path = file["filename"].text, name = (path as NSString).lastPathComponent
        return ListCustomRow(active: selected?["filename"] == file["filename"], onClick: { selectedPath = path }) { _ in
            FileTypeIcon(filename: name, size: 16)
            Text(verbatim: name).font(.app(size: 13)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            GitHubChangeCount(item: file)
        }
        .tooltip(path)
    }

    @ViewBuilder private func detail(height: CGFloat) -> some View {
        if let file = selected {
            VStack(spacing: 0) {
                fileHeader(file)
                Divider()
                if loadingPatch {
                    Skeleton(type: .text, lines: 6).padding(16)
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
            .padding(.leading, 16).padding(.trailing, 24).padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else if service.sections[.files]?.loading == true {
            Skeleton(type: .text, lines: 6).padding(24)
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
