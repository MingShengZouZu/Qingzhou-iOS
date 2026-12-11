import SwiftUI
import UIKit
import ImageIO
import QingzhouCore
import QingzhouSMB

private struct ZoomableImageScrollView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1.0
        scroll.maximumZoomScale = 4.0
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.backgroundColor = .black

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])

        context.coordinator.imageView = imageView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        return scroll
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
            uiView.setZoomScale(1.0, animated: false)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            let targetScale: CGFloat = scrollView.zoomScale > 1.2 ? 1.0 : 2.5
            scrollView.setZoomScale(targetScale, animated: true)
        }
    }
}

private struct ImageExifInfo {
    var dimensions: String = "未知"
    var camera: String?
    var lensInfo: String?
    var dateTaken: String?
    var colorModel: String?

    static func extract(from data: Data) -> ImageExifInfo {
        var info = ImageExifInfo()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return info
        }
        if let w = props[kCGImagePropertyPixelWidth] as? Int,
           let h = props[kCGImagePropertyPixelHeight] as? Int {
            info.dimensions = "\(w) × \(h)"
        }
        info.colorModel = props[kCGImagePropertyColorModel] as? String
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            let make = tiff[kCGImagePropertyTIFFMake] as? String ?? ""
            let model = tiff[kCGImagePropertyTIFFModel] as? String ?? ""
            let combined = "\(make) \(model)".trimmingCharacters(in: .whitespaces)
            if !combined.isEmpty { info.camera = combined }
        }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            info.dateTaken = exif[kCGImagePropertyExifDateTimeOriginal] as? String
            var specs: [String] = []
            if let f = exif[kCGImagePropertyExifFNumber] as? Double {
                specs.append(String(format: "f/%.1f", f))
            }
            if let exp = exif[kCGImagePropertyExifExposureTime] as? Double, exp > 0 {
                specs.append(exp < 1 ? "1/\(Int(round(1.0 / exp)))s" : String(format: "%.1fs", exp))
            }
            if let isos = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isos.first {
                specs.append("ISO \(iso)")
            }
            if !specs.isEmpty { info.lensInfo = specs.joined(separator: " · ") }
        }
        return info
    }
}

struct ImageGalleryView: View {
    let server: SmbServer
    let shareName: String
    let images: [SmbFileItem]
    let initialIndex: Int
    let onClose: () -> Void

    @State private var currentIndex: Int
    @State private var loadedImages: [String: UIImage] = [:]
    @State private var exifCache: [String: ImageExifInfo] = [:]
    @State private var showControls = true
    @State private var showExifSheet = false

    init(
        server: SmbServer,
        shareName: String,
        images: [SmbFileItem],
        initialIndex: Int,
        onClose: @escaping () -> Void
    ) {
        self.server = server
        self.shareName = shareName
        self.images = images
        self.initialIndex = initialIndex
        self.onClose = onClose
        _currentIndex = State(initialValue: max(0, min(initialIndex, max(images.count - 1, 0))))
    }

    private var currentItem: SmbFileItem? {
        guard images.indices.contains(currentIndex) else { return nil }
        return images[currentIndex]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(images.enumerated()), id: \.element.id) { idx, item in
                    Group {
                        if let img = loadedImages[item.path] {
                            ZoomableImageScrollView(image: img)
                        } else {
                            ProgressView("正在加载原图...")
                                .tint(.white)
                                .foregroundStyle(.white)
                        }
                    }
                    .tag(idx)
                    .task(id: item.path) {
                        await loadImageIfNeeded(item)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showControls.toggle()
                }
            }

            if showControls, let item = currentItem {
                VStack {
                    HStack(spacing: 12) {
                        Button(action: onClose) {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.black.opacity(0.5), in: Circle())
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(currentIndex + 1) / \(images.count) · \(SmbPathUtils.formatSize(item.size))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.75))
                        }

                        Spacer()

                        Button {
                            TransferManager.shared.enqueueDownload(server: server, shareName: shareName, item: item)
                        } label: {
                            Image(systemName: "arrow.down.circle")
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.5), in: Circle())
                        }

                        Button {
                            showExifSheet = true
                        } label: {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.5), in: Circle())
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                    Spacer()
                }
            }
        }
        .statusBarHidden(!showControls)
        .sheet(isPresented: $showExifSheet) {
            if let item = currentItem {
                let exif = exifCache[item.path] ?? ImageExifInfo()
                NavigationStack {
                    List {
                        LabeledContent("文件名", value: item.name)
                        LabeledContent("尺寸", value: exif.dimensions)
                        LabeledContent("大小", value: SmbPathUtils.formatSize(item.size))
                        if let colorModel = exif.colorModel {
                            LabeledContent("色彩空间", value: colorModel)
                        }
                        if let camera = exif.camera {
                            LabeledContent("拍摄设备", value: camera)
                        }
                        if let lens = exif.lensInfo {
                            LabeledContent("曝光参数", value: lens)
                        }
                        if let date = exif.dateTaken {
                            LabeledContent("拍摄时间", value: date)
                        }
                    }
                    .navigationTitle("图片信息与 EXIF")
                    .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func loadImageIfNeeded(_ item: SmbFileItem) async {
        guard loadedImages[item.path] == nil else { return }
        do {
            let data = try await SmbClientService.shared.readFileData(
                server: server,
                shareName: shareName,
                remotePath: item.path,
                maxBytes: 40 * 1024 * 1024
            )
            let exif = ImageExifInfo.extract(from: data)
            if let img = UIImage(data: data) {
                loadedImages[item.path] = img
                exifCache[item.path] = exif
            }
        } catch {
            DebugLogStore.shared.log(.error, tag: "Gallery", "图片加载失败 \(item.name): \(error.localizedDescription)")
        }
    }
}
