import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

/// Always-present, non-overlapping toolbar button that sits natively inside page headers:
/// - Idle: compact circular frosted glass icon button (34x34) so users can always open the Transfer Panel.
/// - Active transfer: smoothly morphs into a tinted capsule showing active task count & live speed.
struct TransferCapsuleButton: View {
    let onTap: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let manager = TransferManager.shared
        let active = manager.activeTasks
        let palette = QingzhouPalette.current(for: colorScheme)

        Button(action: onTap) {
            HStack(spacing: 6) {
                if !active.isEmpty {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(palette.primary)
                    Text("\(active.count) · \(SmbPathUtils.formatSpeed(manager.aggregateSpeedBytesPerSec))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(1)
                } else {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.primary)
                        if !manager.tasks.isEmpty {
                            Circle()
                                .fill(palette.tertiary)
                                .frame(width: 7, height: 7)
                                .offset(x: 4, y: -3)
                        }
                    }
                }
            }
            .frame(minWidth: 34, minHeight: 34)
            .padding(.horizontal, active.isEmpty ? 0 : 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        active.isEmpty ? palette.outline.opacity(0.28) : palette.primary.opacity(0.65),
                        lineWidth: 1
                    )
            )
            .animation(.spring(response: 0.32, dampingFraction: 0.8), value: active.isEmpty)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("传输面板")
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
