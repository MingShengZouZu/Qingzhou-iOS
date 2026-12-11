import SwiftUI
import UIKit
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

struct TextViewerView: View {
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var content: String = ""
    @State private var isEditing = false
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var fontSize: CGFloat = 14
    @State private var statusBanner: String?
    @State private var errorMessage: String?

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            VStack(spacing: 0) {
                if let statusBanner {
                    Text(statusBanner)
                        .font(.caption)
                        .foregroundStyle(palette.tertiary)
                        .padding(.vertical, 6)
                }

                if isLoading {
                    Spacer()
                    ProgressView("正在读取文本内容...")
                    Spacer()
                } else if let errorMessage {
                    Spacer()
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(24)
                    Spacer()
                } else if isEditing {
                    TextEditor(text: $content)
                        .font(.system(size: fontSize, design: .monospaced))
                        .padding(12)
                } else {
                    ScrollView {
                        Text(content)
                            .font(.system(size: fontSize, design: .monospaced))
                            .foregroundStyle(palette.onBackground)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(16)
                    }
                }
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", action: onClose)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { fontSize = max(10, fontSize - 2) } label: {
                        Image(systemName: "textformat.size.smaller")
                    }
                    Button { fontSize = min(26, fontSize + 2) } label: {
                        Image(systemName: "textformat.size.larger")
                    }
                    Button {
                        UIPasteboard.general.string = content
                        flash("已复制全部文本")
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    if isEditing {
                        Button(isSaving ? "保存中..." : "保存回 SMB") {
                            Task { await saveToSmb() }
                        }
                        .disabled(isSaving)
                    } else {
                        Button("编辑") {
                            isEditing = true
                        }
                    }
                }
            }
        }
        .task {
            await loadText()
        }
    }

    private func loadText() async {
        isLoading = true
        errorMessage = nil
        do {
            let data = try await SmbClientService.shared.readFileData(
                server: server,
                shareName: shareName,
                remotePath: item.path,
                maxBytes: 4 * 1024 * 1024
            )
            content = Self.decodeText(data)
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "Text", "文本读取失败: \(error.localizedDescription)")
        }
        isLoading = false
    }

    private func saveToSmb() async {
        isSaving = true
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("edit_\(UUID().uuidString)_\(item.name)")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        do {
            try Data(content.utf8).write(to: tempURL, options: .atomic)
            try await SmbClientService.shared.uploadItem(
                server: server,
                shareName: shareName,
                localURL: tempURL,
                toRemotePath: item.path
            ) { _ in true }
            isEditing = false
            flash("已保存到 SMB 服务器")
            DebugLogStore.shared.log(.info, tag: "Text", "保存文本成功: \(item.name)")
        } catch {
            flash("保存失败：\(error.localizedDescription)")
            DebugLogStore.shared.log(.error, tag: "Text", "保存文本失败: \(error.localizedDescription)")
        }
        isSaving = false
    }

    private func flash(_ msg: String) {
        statusBanner = msg
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if statusBanner == msg { statusBanner = nil }
        }
    }

    private static func decodeText(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let gbk = String(data: data, encoding: String.Encoding(rawValue: gb18030)) { return gbk }
        return String(decoding: data, as: UTF8.self)
    }
}
