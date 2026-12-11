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
        let cacheRev = ThumbnailCacheNotifier.shared.revision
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
        .task(id: "\(server?.id ?? "")|\(shareName)|\(item.path)|\(enableThumbnails)|\(cacheRev)") {
            guard enableThumbnails, item.category == .image, let server else {
                if !enableThumbnails { image = nil }
                return
            }
            if image != nil { return }
            image = await ThumbnailCache.shared.thumbnail(for: server, shareName: shareName, item: item)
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
