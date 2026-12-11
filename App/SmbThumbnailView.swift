import SwiftUI
import UIKit
import QingzhouCore
import QingzhouDesignSystem
import QingzhouIndex

struct SmbThumbnailView: View {
    let server: SmbServer?
    let shareName: String
    let item: SmbFileItem
    let size: CGFloat
    let cornerRadius: CGFloat

    @AppStorage("qz_enable_thumbnails") private var enableThumbnails: Bool = true
    @State private var image: UIImage?

    var body: some View {
        let accent = QingzhouCategoryAccent.color(for: item.category)
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                Image(systemName: iconName)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: size, height: size)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        }
        // Stable task ID (never cancelled by prewarm revision ticks!)
        .task(id: "\(server?.id ?? "")|\(shareName)|\(item.path)|\(enableThumbnails)") {
            guard enableThumbnails, item.category == .image, let server else {
                image = nil
                return
            }
            if let cached = await ThumbnailCache.shared.cachedThumbnailOnly(for: server.id, shareName: shareName, item: item) {
                image = cached
                return
            }
            image = await ThumbnailCache.shared.thumbnail(for: server, shareName: shareName, item: item)
        }
        .onChange(of: ThumbnailCacheNotifier.shared.revision) { _, _ in
            guard enableThumbnails, image == nil, item.category == .image, let server else { return }
            Task {
                if let cached = await ThumbnailCache.shared.cachedThumbnailOnly(for: server.id, shareName: shareName, item: item) {
                    image = cached
                }
            }
        }
    }

    private var iconName: String {
        switch item.category {
        case .folder: return "folder.fill"
        case .image: return "photo.fill"
        case .video: return "film.fill"
        case .audio: return "music.note"
        case .document: return "doc.text.fill"
        case .archive: return "archivebox.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .apk: return "shippingbox.fill"
        case .other: return "doc.fill"
        }
    }
}
