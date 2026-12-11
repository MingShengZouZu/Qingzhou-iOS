import SwiftUI
import PDFKit
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

private struct PDFKitSurfaceView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = document
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document !== document {
            uiView.document = document
        }
    }
}

struct PdfViewerView: View {
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var document: PDFDocument?
    @State private var localTempURL: URL?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            ZStack {
                palette.background.ignoresSafeArea()

                if isLoading {
                    ProgressView("正在加载 PDF 文档...")
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.badge.ellipsis")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(palette.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                } else if let document {
                    PDFKitSurfaceView(document: document)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        cleanupTemp()
                        onClose()
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let doc = document {
                        Text("\(doc.pageCount) 页")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    if let localTempURL {
                        ShareLink(item: localTempURL) {
                            Image(systemName: "square.and.arrow.up")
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
            await loadPdf()
        }
        .onDisappear {
            cleanupTemp()
        }
    }

    private func loadPdf() async {
        isLoading = true
        errorMessage = nil
        do {
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("QingzhouPreview", isDirectory: true)
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let dest = tempDir.appendingPathComponent(item.name)
            try? FileManager.default.removeItem(at: dest)

            try await SmbClientService.shared.downloadItem(
                server: server,
                shareName: shareName,
                remotePath: item.path,
                to: dest
            ) { _, _ in true }

            if let pdf = PDFDocument(url: dest) {
                localTempURL = dest
                document = pdf
            } else {
                errorMessage = "无法解析该 PDF 文件，请尝试用其他应用打开。"
            }
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "PDF", "PDF 加载失败: \(error.localizedDescription)")
        }
        isLoading = false
    }

    private func cleanupTemp() {
        if let localTempURL {
            try? FileManager.default.removeItem(at: localTempURL)
        }
        localTempURL = nil
    }
}
