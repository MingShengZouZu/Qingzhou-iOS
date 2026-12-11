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
    @State private var savedContent: String = ""
    @State private var isEditing = false
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var fontSize: CGFloat = 15
    @State private var toastMessage: String?
    @State private var toastIsError = false
    @State private var errorMessage: String?
    @State private var showDiscardDialog = false

    private var hasUnsavedChanges: Bool {
        content != savedContent
    }

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            ZStack(alignment: .bottom) {
                palette.background.ignoresSafeArea()

                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在读取文本内容...")
                            .font(.subheadline)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView(
                        "无法读取文件",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isEditing {
                    TextEditor(text: $content)
                        .font(.system(size: fontSize, design: .monospaced))
                        .foregroundStyle(palette.onBackground)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        Text(content)
                            .font(.system(size: fontSize, design: .monospaced))
                            .foregroundStyle(palette.onBackground)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(18)
                    }
                }

                // Apple-style floating feedback pill
                if let toastMessage {
                    HStack(spacing: 8) {
                        Image(systemName: toastIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(toastIsError ? .red : palette.tertiary)
                        Text(toastMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.onBackground)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.outline.opacity(0.25), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: toastMessage)
            .navigationTitle(isEditing && hasUnsavedChanges ? "\(item.name) •" : item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Leading: consistent Apple back button
                ToolbarItem(placement: .topBarLeading) {
                    if isEditing {
                        Button {
                            if hasUnsavedChanges {
                                showDiscardDialog = true
                            } else {
                                isEditing = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.backward")
                                    .font(.body.weight(.semibold))
                                Text("返回")
                            }
                        }
                        .disabled(isSaving)
                    } else {
                        Button {
                            onClose()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.backward")
                                    .font(.body.weight(.semibold))
                                Text("返回")
                            }
                        }
                    }
                }

                // Trailing: Apple-native Edit / Save + overflow menu
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isEditing {
                        Button {
                            Task { _ = await saveToSmb() }
                        } label: {
                            if isSaving {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("保存")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(isSaving || !hasUnsavedChanges)
                    } else {
                        Menu {
                            Button {
                                fontSize = min(26, fontSize + 2)
                            } label: {
                                Label("增大字号", systemImage: "textformat.size.larger")
                            }
                            Button {
                                fontSize = max(10, fontSize - 2)
                            } label: {
                                Label("减小字号", systemImage: "textformat.size.smaller")
                            }
                            Divider()
                            Button {
                                UIPasteboard.general.string = content
                                showToast("已复制全部文本")
                            } label: {
                                Label("复制全部文本", systemImage: "doc.on.doc")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .disabled(isLoading || errorMessage != nil)

                        Button("编辑") {
                            isEditing = true
                        }
                        .fontWeight(.semibold)
                        .disabled(isLoading || errorMessage != nil)
                    }
                }
            }
            .confirmationDialog(
                "存在未保存的更改",
                isPresented: $showDiscardDialog,
                titleVisibility: .visible
            ) {
                Button("保存并返回") {
                    Task {
                        if await saveToSmb() {
                            isEditing = false
                        }
                    }
                }
                Button("放弃更改", role: .destructive) {
                    content = savedContent
                    isEditing = false
                }
                Button("继续编辑", role: .cancel) {}
            } message: {
                Text("你可以先将修改保存到 SMB 服务器，或放弃本次编辑。")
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
            let decoded = Self.decodeText(data)
            content = decoded
            savedContent = decoded
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "Text", "文本读取失败: \(error.localizedDescription)")
        }
        isLoading = false
    }

    @discardableResult
    private func saveToSmb() async -> Bool {
        isSaving = true
        defer { isSaving = false }
        do {
            try await SmbClientService.shared.overwriteFileData(
                server: server,
                shareName: shareName,
                remotePath: item.path,
                data: Data(content.utf8)
            )
            savedContent = content
            showToast("已保存")
            return true
        } catch {
            showToast("保存失败：\(error.localizedDescription)", isError: true)
            DebugLogStore.shared.log(.error, tag: "Text", "保存文本失败: \(error.localizedDescription)")
            return false
        }
    }

    private func showToast(_ msg: String, isError: Bool = false) {
        toastIsError = isError
        toastMessage = msg
        Task {
            try? await Task.sleep(for: .seconds(isError ? 3.5 : 2.0))
            if toastMessage == msg {
                toastMessage = nil
            }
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
