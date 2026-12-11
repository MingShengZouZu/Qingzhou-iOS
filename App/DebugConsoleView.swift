import SwiftUI
import UIKit
import QingzhouCore

struct DebugConsoleView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copiedToast = false

    var body: some View {
        let store = DebugLogStore.shared
        NavigationStack {
            List {
                ForEach(store.entries.reversed()) { entry in
                    Text(entry.formattedLine)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(color(for: entry.level))
                        .textSelection(.enabled)
                }
            }
            .listStyle(.plain)
            .navigationTitle("轻舟调试日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("写入测试") {
                        store.log(.info, tag: "Diag", "手动测试日志 · 内存与 UI 正常")
                    }
                    Button(copiedToast ? "已复制" : "复制全部") {
                        UIPasteboard.general.string = store.exportText()
                        copiedToast = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedToast = false
                        }
                    }
                    Button("清空", role: .destructive) {
                        store.clear()
                    }
                }
            }
        }
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .info: return .primary
        case .warn: return .orange
        case .error: return .red
        }
    }
}
