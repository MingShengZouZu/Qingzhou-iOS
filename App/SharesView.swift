import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

struct SharesView: View {
    let server: SmbServer
    let onSelectShare: (String) -> Void
    let onBack: () -> Void
    let onOpenTransfers: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var shares: [SmbShareInfo] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 14),
            count: sizeClass == .regular ? 3 : 1
        )

        VStack(spacing: 0) {
            // Frosted top bar
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(server.name)
                        .font(.headline)
                        .foregroundStyle(palette.onBackground)
                    Text(server.hostDisplay)
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                Spacer()

                TransferCapsuleButton(onTap: onOpenTransfers)

                Button {
                    Task { await loadShares() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, sizeClass == .regular ? 28 : 16)
            .padding(.vertical, 12)

            if isLoading {
                Spacer()
                ProgressView("正在连接 SMB 并枚举共享目录...")
                Spacer()
            } else if let errorMessage {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.orange)
                    Text("无法连接到 \(server.hostDisplay)")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("重试") {
                        Task { await loadShares() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                Spacer()
            } else if shares.isEmpty {
                Spacer()
                ContentUnavailableView(
                    "未发现可见共享目录",
                    systemImage: "folder.badge.questionmark",
                    description: Text("请检查服务器是否已开启 SMB 共享权限，或在设备编辑页手动指定共享名。")
                )
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(shares) { share in
                            Button {
                                onSelectShare(share.name)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "folder.fill")
                                        .font(.title2)
                                        .foregroundStyle(QingzhouCategoryAccent.folder)
                                        .frame(width: 46, height: 46)
                                        .background(QingzhouCategoryAccent.folder.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(share.name)
                                            .font(.headline)
                                            .foregroundStyle(palette.onBackground)
                                        Text(share.comment.isEmpty ? "SMB 共享目录" : share.comment)
                                            .font(.caption)
                                            .foregroundStyle(palette.onSurfaceVariant)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                                .padding(16)
                                .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(palette.outline.opacity(0.28), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                    .padding(.vertical, 12)
                }
            }
        }
        .task(id: server.id) {
            await loadShares()
        }
    }

    private func loadShares() async {
        isLoading = true
        errorMessage = nil
        do {
            let result = try await SmbClientService.shared.listShares(server: server)
            shares = result
            ServerRepository.shared.markConnected(id: server.id)
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "Shares", "枚举共享失败: \(error.localizedDescription)")
        }
        isLoading = false
    }
}
