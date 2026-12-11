import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

private struct ServerEditorDraft: Identifiable {
    let id = UUID()
    let existingServer: SmbServer?
    let prefilledName: String
    let prefilledHost: String
    let prefilledPort: Int

    init(existingServer: SmbServer) {
        self.existingServer = existingServer
        self.prefilledName = existingServer.name
        self.prefilledHost = existingServer.host
        self.prefilledPort = existingServer.port
    }

    init(discovered: DiscoveredLanHost) {
        self.existingServer = nil
        self.prefilledName = discovered.name
        self.prefilledHost = discovered.host
        self.prefilledPort = discovered.port
    }

    init() {
        self.existingServer = nil
        self.prefilledName = ""
        self.prefilledHost = ""
        self.prefilledPort = 445
    }
}

struct DevicesView: View {
    let onOpenServer: (SmbServer) -> Void
    let onOpenTransfers: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var onlineStatus: [String: Bool] = [:]
    @State private var showLanSheet = false
    @State private var editorDraft: ServerEditorDraft?

    var body: some View {
        let repo = ServerRepository.shared
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("设备")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.onBackground)
                            Text("SMB 2.0.2 ～ 3.1.1 · Keychain 硬件加密凭据")
                                .font(.subheadline)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Spacer()

                        TransferCapsuleButton(onTap: onOpenTransfers)

                        Button {
                            showLanSheet = true
                        } label: {
                            Label("扫描局域网", systemImage: "dot.radiowaves.left.and.right")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(palette.primaryContainer.opacity(0.85), in: Capsule())
                                .foregroundStyle(palette.primary)
                        }
                        .buttonStyle(.plain)

                        Button {
                            editorDraft = ServerEditorDraft()
                        } label: {
                            Label("添加", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(palette.primary, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }

                    if repo.servers.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "externaldrive.badge.wifi")
                                .font(.system(size: 44))
                                .foregroundStyle(palette.primary)
                            Text("暂未添加 SMB 服务器")
                                .font(.headline)
                                .foregroundStyle(palette.onBackground)
                            Text("点击「扫描局域网」一键发现同一 Wi-Fi 下的 Windows / macOS / NAS，或手动添加主机地址。")
                                .font(.footnote)
                                .foregroundStyle(palette.onSurfaceVariant)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(32)
                        .background(palette.surfaceLowest.opacity(0.84), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    } else {
                        let columns = Array(
                            repeating: GridItem(.flexible(), spacing: 14),
                            count: sizeClass == .regular ? 2 : 1
                        )
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(repo.servers) { server in
                                serverCard(server, palette: palette)
                            }
                        }
                    }
                }
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
            .scrollContentBackground(.hidden)
            .refreshable {
                await refreshOnlineStates()
            }
            .task {
                await refreshOnlineStates()
            }
            .sheet(isPresented: $showLanSheet) {
                LanDiscoverySheet { host in
                    showLanSheet = false
                    // Present editor cleanly after dismissal using `.sheet(item:)` so fields are always prefilled on first tap
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        editorDraft = ServerEditorDraft(discovered: host)
                    }
                }
            }
            .sheet(item: $editorDraft) { draft in
                ServerEditorSheet(draft: draft) { saved in
                    ServerRepository.shared.upsert(saved)
                    editorDraft = nil
                    Task { await refreshOnlineStates() }
                }
            }
        }
    }

    @ViewBuilder
    private func serverCard(_ server: SmbServer, palette: QingzhouPalette) -> some View {
        let isOnline = onlineStatus[server.id]
        Button {
            onOpenServer(server)
        } label: {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "server.rack")
                        .font(.title2)
                        .foregroundStyle(palette.primary)
                        .frame(width: 48, height: 48)
                        .background(palette.primaryContainer.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Circle()
                        .fill(isOnline == true ? Color.green : (isOnline == false ? Color.gray.opacity(0.5) : Color.orange))
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(palette.surfaceLowest, lineWidth: 2))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(server.name)
                        .font(.headline)
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(1)
                    Text(server.displayAddress)
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                    Text(server.isGuest ? "访客连接" : (server.username.isEmpty ? "匿名" : "用户：\(server.username)"))
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant.opacity(0.85))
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
        .contextMenu {
            Button {
                editorDraft = ServerEditorDraft(existingServer: server)
            } label: {
                Label("编辑服务器", systemImage: "pencil")
            }
            Button(role: .destructive) {
                ServerRepository.shared.delete(id: server.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func refreshOnlineStates() async {
        let list = ServerRepository.shared.servers
        await withTaskGroup(of: (String, Bool).self) { group in
            for srv in list {
                group.addTask {
                    let ok = await LanScanner.probeOnline(host: srv.host, port: srv.port, timeoutMillis: 650)
                    return (srv.id, ok)
                }
            }
            for await (id, ok) in group {
                onlineStatus[id] = ok
            }
        }
    }
}

private struct LanDiscoverySheet: View {
    let onSelect: (DiscoveredLanHost) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scanner = LanScanner()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        if scanner.isScanning {
                            ProgressView()
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(scanner.statusText.isEmpty ? "准备扫描..." : scanner.statusText)
                                .font(.subheadline)
                            if scanner.isScanning {
                                ProgressView(value: scanner.scanProgress)
                            }
                        }
                    }
                }

                Section("发现的设备（点击自动填入设备名与 IP）") {
                    if scanner.discovered.isEmpty {
                        Text(scanner.isScanning ? "正在探测局域网 Bonjour 与 445 端口..." : "未发现设备，请确认已授予「本地网络」权限")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(scanner.discovered) { item in
                            Button {
                                onSelect(item)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text("IP / 主机：\(item.host):\(item.port) · \(item.source)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("局域网一键发现")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        scanner.stopScan()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(scanner.isScanning ? "停止" : "重新扫描") {
                        if scanner.isScanning {
                            scanner.stopScan()
                        } else {
                            scanner.startScan()
                        }
                    }
                }
            }
            .onAppear { scanner.startScan() }
            .onDisappear { scanner.stopScan() }
        }
    }
}

private struct ServerEditorSheet: View {
    let draft: ServerEditorDraft
    let onSave: (SmbServer) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var host: String
    @State private var portText: String
    @State private var shareName: String
    @State private var isGuest: Bool
    @State private var username: String
    @State private var password: String
    @State private var domain: String

    init(draft: ServerEditorDraft, onSave: @escaping (SmbServer) -> Void) {
        self.draft = draft
        self.onSave = onSave
        let existing = draft.existingServer
        _name = State(initialValue: draft.prefilledName)
        _host = State(initialValue: draft.prefilledHost)
        _portText = State(initialValue: String(draft.prefilledPort))
        _shareName = State(initialValue: existing?.shareName ?? "")
        _isGuest = State(initialValue: existing?.isGuest ?? false)
        _username = State(initialValue: existing?.username ?? "")
        _password = State(initialValue: existing?.password ?? "")
        _domain = State(initialValue: existing?.domain ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本连接") {
                    TextField("设备名称 / 备注（如 客厅 NAS / 书房 PC）", text: $name)
                    TextField("IP 地址或主机名（如 192.168.1.100）", text: $host)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("端口（默认 445）", text: $portText)
                        .keyboardType(.numberPad)
                    TextField("默认共享名（留空则自动枚举全部共享）", text: $shareName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("身份凭据（Keychain 加密存储）") {
                    Toggle("访客 / 匿名登录", isOn: $isGuest)
                    if !isGuest {
                        TextField("用户名", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("密码", text: $password)
                        TextField("域 / 工作组（可选）", text: $domain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
            }
            .navigationTitle(draft.existingServer == nil ? "添加 SMB 设备" : "编辑 SMB 设备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanHost.isEmpty else { return }
                        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let server = SmbServer(
                            id: draft.existingServer?.id ?? UUID().uuidString,
                            name: cleanName.isEmpty ? cleanHost : cleanName,
                            host: cleanHost,
                            port: Int(portText) ?? 445,
                            shareName: shareName.trimmingCharacters(in: .whitespacesAndNewlines),
                            isGuest: isGuest,
                            username: isGuest ? "" : username.trimmingCharacters(in: .whitespacesAndNewlines),
                            password: isGuest ? "" : password,
                            domain: isGuest ? "" : domain.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        onSave(server)
                    }
                    .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
