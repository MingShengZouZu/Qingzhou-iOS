import SwiftUI
import QingzhouCore
import QingzhouDesignSystem

struct DevicesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var servers: [SmbServer] = []
    @State private var showAddSheet = false
    @State private var draftName = ""
    @State private var draftHost = ""
    @State private var draftUsername = ""

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("设备")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.onBackground)
                            Text("SMB 2.0.2 ～ 3.1.1 局域网服务器")
                                .font(.subheadline)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Spacer()
                        Button {
                            showAddSheet = true
                        } label: {
                            Label("添加设备", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(palette.primary, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }

                    if servers.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "externaldrive.badge.wifi")
                                .font(.system(size: 44))
                                .foregroundStyle(palette.primary)
                            Text("暂未添加 SMB 服务器")
                                .font(.headline)
                                .foregroundStyle(palette.onBackground)
                            Text("点击右上角添加局域网 Windows / macOS / NAS 设备；Phase 1 将接入 Bonjour + 445 并发一键发现。")
                                .font(.footnote)
                                .foregroundStyle(palette.onSurfaceVariant)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(32)
                        .background(palette.surfaceLowest.opacity(0.84), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    } else {
                        ForEach(servers) { server in
                            HStack(spacing: 14) {
                                Image(systemName: "server.rack")
                                    .font(.title2)
                                    .foregroundStyle(palette.primary)
                                    .frame(width: 44, height: 44)
                                    .background(palette.primaryContainer.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(server.name)
                                        .font(.headline)
                                        .foregroundStyle(palette.onBackground)
                                    Text(server.displayAddress)
                                        .font(.caption)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            .padding(16)
                            .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
            .scrollContentBackground(.hidden)
            .sheet(isPresented: $showAddSheet) {
                NavigationStack {
                    Form {
                        Section("服务器信息") {
                            TextField("显示名称（如 客厅 NAS）", text: $draftName)
                            TextField("主机地址（如 192.168.1.100）", text: $draftHost)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("用户名（访客可留空）", text: $draftUsername)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .navigationTitle("添加 SMB 设备")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showAddSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                let host = draftHost.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !host.isEmpty else { return }
                                let server = SmbServer(
                                    name: draftName.isEmpty ? host : draftName,
                                    host: host,
                                    isGuest: draftUsername.isEmpty,
                                    username: draftUsername
                                )
                                servers.append(server)
                                DebugLogStore.shared.log(.info, tag: "Devices", "新增占位设备: \(server.name) (\(server.hostDisplay))")
                                draftName = ""
                                draftHost = ""
                                draftUsername = ""
                                showAddSheet = false
                            }
                            .disabled(draftHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }
}
