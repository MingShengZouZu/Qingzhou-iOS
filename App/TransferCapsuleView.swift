import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

/// Top-right morphing transfer capsule matching Qingzhou's signature active-transfer indicator.
struct TransferCapsuleButton: View {
    let onTap: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let manager = TransferManager.shared
        let active = manager.activeTasks
        let palette = QingzhouPalette.current(for: colorScheme)

        if !manager.tasks.isEmpty {
            Button(action: onTap) {
                HStack(spacing: 8) {
                    if !active.isEmpty {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(palette.primary)
                        Text("\(active.count) 任务 · \(SmbPathUtils.formatSpeed(manager.aggregateSpeedBytesPerSec))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.onBackground)
                    } else {
                        Image(systemName: "arrow.up.arrow.down.circle.fill")
                            .foregroundStyle(palette.tertiary)
                        Text("传输记录 (\(manager.tasks.count))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.onBackground)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(palette.primary.opacity(active.isEmpty ? 0.25 : 0.6), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .transition(.scale.combined(with: .opacity))
        }
    }
}

struct TransfersSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let manager = TransferManager.shared
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            Group {
                if manager.tasks.isEmpty {
                    ContentUnavailableView(
                        "暂无传输任务",
                        systemImage: "arrow.up.arrow.down.circle",
                        description: Text("在文件浏览器中下载或上传文件后，这里将实时显示速率与进度。")
                    )
                } else {
                    List {
                        ForEach(manager.tasks) { task in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    Image(systemName: task.direction == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(task.direction == .download ? palette.primary : palette.tertiary)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(task.fileName)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text(task.destinationLabel)
                                            .font(.caption2)
                                            .foregroundStyle(palette.onSurfaceVariant)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    if task.isActive {
                                        Button(role: .destructive) {
                                            manager.cancel(taskId: task.id)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        statusBadge(for: task.status)
                                    }
                                }

                                if task.status == .running {
                                    ProgressView(value: task.progress)
                                        .tint(palette.primary)
                                    HStack {
                                        Text("\(SmbPathUtils.formatSize(task.bytesTransferred)) / \(SmbPathUtils.formatSize(task.totalBytes))")
                                        Spacer()
                                        Text(SmbPathUtils.formatSpeed(task.speedBytesPerSec))
                                    }
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.onSurfaceVariant)
                                } else if let err = task.errorMessage, !err.isEmpty {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("传输面板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if manager.tasks.contains(where: { !$0.isActive }) {
                        Button("清除已完成") {
                            manager.clearFinished()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func statusBadge(for status: TransferStatus) -> some View {
        switch status {
        case .completed:
            Label("已完成", systemImage: "checkmark.circle.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.green)
        case .failed:
            Label("失败", systemImage: "exclamationmark.triangle.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.red)
        case .cancelled:
            Text("已取消")
                .font(.caption2)
                .foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }
}
