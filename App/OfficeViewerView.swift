import SwiftUI
import QuickLook
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

private struct QuickLookSurfaceView: UIViewControllerRepresentable {
    let fileURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        if context.coordinator.fileURL != fileURL {
            context.coordinator.fileURL = fileURL
            uiViewController.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var fileURL: URL
        init(fileURL: URL) { self.fileURL = fileURL }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            fileURL as NSURL
        }
    }
}

/// High-fidelity in-app Office (DOCX/XLSX/PPTX/CSV) & universal QuickLook previewer with built-in system Share ("用其他应用打开").
struct OfficeViewerView: View {
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var localURL: URL?
    @State private var progress: Double = 0
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            ZStack {
                palette.background.ignoresSafeArea()

                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView(value: progress > 0 ? progress : nil)
                            .frame(maxWidth: 220)
                        Text("正在缓冲 \(item.name)...")
                            .font(.caption)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(palette.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                } else if let localURL {
                    QuickLookSurfaceView(fileURL: localURL)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        cleanup()
                        onClose()
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let localURL {
                        ShareLink(item: localURL) {
                            Label("用其他应用打开", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        TransferManager.shared.enqueueDownload(server: server, shareName: shareName, item: item)
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                }
            }
        }
        .task {
            await fetchForPreview()
        }
        .onDisappear {
            cleanup()
        }
    }

    private func fetchForPreview() async {
        isLoading = true
        errorMessage = nil
        do {
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("QingzhouQuickLook", isDirectory: true)
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let dest = tempDir.appendingPathComponent(item.name)
            try? FileManager.default.removeItem(at: dest)

            let totalSize = max(item.size, 1)
            try await SmbClientService.shared.downloadItem(
                server: server,
                shareName: shareName,
                remotePath: item.path,
                to: dest
            ) { bytes, total in
                let denom = total > 0 ? total : totalSize
                let ratio = min(max(Double(bytes) / Double(denom), 0), 1)
                Task { @MainActor in
                    progress = ratio
                }
                return true
            }
            localURL = dest
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "QuickLook", "文档缓冲失败: \(error.localizedDescription)")
        }
        isLoading = false
    }

    private func cleanup() {
        if let localURL {
            try? FileManager.default.removeItem(at: localURL)
        }
        localURL = nil
    }
}
