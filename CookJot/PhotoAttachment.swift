import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit

enum PhotoFiles {
    private static let directory: URL = {
        if ProcessInfo.processInfo.arguments.contains("-ui-test") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("CookJotPhotosQA-\(UUID())")
        }
        return URL.applicationSupportDirectory.appendingPathComponent("CookJotPhotos", isDirectory: true)
    }()

    static func url(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("jpg")
    }

    // Files are immutable. A draft only swaps its reference; canceling it never
    // mutates a saved photo. At the next launch no drafts can still reference it.
    static func prune(keeping ids: Set<UUID>) {
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for file in files ?? [] where file.pathExtension == "jpg" {
            if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !ids.contains(id) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private static func thumbnail(_ source: CGImageSource, pixels: Int) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }

    static func preview(_ id: UUID, pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url(id) as CFURL, nil) else { return nil }
        return thumbnail(source, pixels: pixels)
    }

    static func storeImport(_ data: Data) throws -> UUID {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = thumbnail(source, pixels: 3000) else { throw CocoaError(.fileReadCorruptFile) }
        return try store(image)
    }

    static func storeCamera(_ image: UIImage) throws -> UUID {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let scale = min(1, 3000 / longest)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return try store(normalized)
    }

    private static func store(_ image: UIImage) throws -> UUID {
        guard let data = image.jpegData(compressionQuality: 0.88) else { throw CocoaError(.fileWriteUnknown) }
        let id = UUID()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url(id), options: .atomic)
        return id
    }
}

@MainActor final class PhotoFlow: ObservableObject {
    struct Photo: Identifiable { let id: UUID }
    @Published var showingPicker = false
    @Published var selection: PhotosPickerItem?
    @Published var showingCamera = false
    @Published var viewing: Photo?
    @Published var sharing: Photo?
    @Published var issue: String?
    @Published private(set) var working = false
    private var receive: ((UUID) -> Void)?

    func pick(_ receive: @escaping (UUID) -> Void) {
        guard !working else { return }
        self.receive = receive
        showingPicker = true
    }

    func capture(_ receive: @escaping (UUID) -> Void) {
        guard !working else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            issue = "這台裝置目前無法拍照。你仍可從照片圖庫匯入。"
            return
        }
        working = true
        Task { @MainActor in
            let allowed: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: allowed = true
            case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
            default: allowed = false
            }
            working = false
            if allowed {
                self.receive = receive
                showingCamera = true
            } else {
                issue = "尚未允許鍋邊記使用相機。可到「設定」開啟相機權限，或從照片圖庫匯入。"
            }
        }
    }

    func importSelection(_ item: PhotosPickerItem) {
        guard let receive, !working else { return }
        self.receive = nil
        working = true
        Task { @MainActor in
            defer { working = false; selection = nil }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadUnknown)
                }
                let id = try await Task.detached(priority: .userInitiated) { try PhotoFiles.storeImport(data) }.value
                receive(id)
            } catch {
                issue = "無法載入這張照片。請重試或選擇另一張。"
            }
        }
    }

    func completeCapture(_ image: UIImage?) {
        showingCamera = false
        let receive = self.receive
        self.receive = nil
        guard let image, let receive else { return }
        do { receive(try PhotoFiles.storeCamera(image)) }
        catch { issue = "無法保留這張照片。請確認可用空間後重試。" }
    }
}

extension View {
    func photoPresentations(_ flow: PhotoFlow) -> some View {
        modifier(PhotoPresentations(flow: flow))
    }
}

private struct PhotoPresentations: ViewModifier {
    @ObservedObject var flow: PhotoFlow
    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $flow.showingPicker, selection: $flow.selection, matching: .images)
            .onChange(of: flow.selection) { _, item in
                if let item { flow.importSelection(item) }
            }
            .fullScreenCover(isPresented: $flow.showingCamera) {
                PhotoCamera(completion: flow.completeCapture).ignoresSafeArea()
            }
            .fullScreenCover(item: $flow.viewing) { photo in
                FullPhoto(id: photo.id)
            }
            .sheet(item: $flow.sharing) { photo in
                // Let iOS supply Save Image and any authorization it requires.
                SystemPhotoShare(url: PhotoFiles.url(photo.id)) { flow.sharing = nil }
                    .presentationDetents([.medium, .large])
            }
            .alert("照片", isPresented: Binding(get: { flow.issue != nil }, set: { if !$0 { flow.issue = nil } })) {
                Button("好", role: .cancel) { flow.issue = nil }
            } message: { Text(flow.issue ?? "") }
    }
}

struct AddPhotoMenu: View {
    @ObservedObject var flow: PhotoFlow
    let entry: String
    var title: String? = nil
    let before: () -> Void
    let receive: (UUID) -> Void
    var body: some View {
        Menu {
            Button {
                before()
                flow.capture(receive)
            } label: { Label("拍照", systemImage: "camera") }
            Button {
                before()
                flow.pick(receive)
            } label: { Label("從照片相簿匯入", systemImage: "photo.on.rectangle") }
        } label: {
            Group {
                if let title {
                    Label(title, systemImage: "photo").labelStyle(.titleAndIcon)
                } else {
                    Image(systemName: "photo").font(.subheadline.weight(.semibold))
                }
            }
            .foregroundStyle(Color.accentColor)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(flow.working)
        .accessibilityLabel(title ?? "新增照片")
        .accessibilityIdentifier(entry + "-add")
    }
}

struct PhotoPreview: View {
    @ObservedObject var flow: PhotoFlow
    let id: UUID
    let entry: String
    let remove: () -> Void
    @State private var thumbnail: UIImage?

    var body: some View {
        Color(uiColor: .secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    Button { flow.viewing = .init(id: id) } label: {
                        Group {
                            if let thumbnail {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(thumbnail == nil)
                    .accessibilityLabel("開啟照片")
                    .accessibilityIdentifier(entry + "-open")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 4) {
                    previewAction("刪除照片", icon: "trash", suffix: "-remove", action: remove)
                    previewAction("分享照片", icon: "square.and.arrow.up", suffix: "-share") {
                        flow.sharing = .init(id: id)
                    }
                    .disabled(thumbnail == nil)
                }
                .padding(6)
            }
            .clipShape(.rect(cornerRadius: 10))
            .task(id: id) {
                thumbnail = nil
                let image = await Task.detached(priority: .userInitiated) { PhotoFiles.preview(id, pixels: 1000) }.value
                guard !Task.isCancelled else { return }
                thumbnail = image
            }
    }

    private func previewAction(_ title: String, icon: String, suffix: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.68), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityIdentifier(entry + suffix)
    }
}

private struct PhotoCamera: UIViewControllerRepresentable {
    let completion: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completion: (UIImage?) -> Void
        init(completion: @escaping (UIImage?) -> Void) { self.completion = completion }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            completion(info[.originalImage] as? UIImage)
        }
    }
}

private struct SystemPhotoShare: UIViewControllerRepresentable {
    let url: URL
    let finished: () -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in finished() }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct FullPhoto: View {
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    let id: UUID
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image { ZoomablePhoto(image: image).ignoresSafeArea() }
            else { ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.6), in: Circle())
            }
            .accessibilityLabel("關閉照片")
            .accessibilityIdentifier("photo-close")
            .padding(.trailing, 12)
        }
        .statusBarHidden()
        .task {
            image = await Task.detached(priority: .userInitiated) { PhotoFiles.preview(id, pixels: 3000) }.value
        }
    }
}

private struct ZoomablePhoto: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> PhotoScrollView { PhotoScrollView(image: image) }
    func updateUIView(_ view: PhotoScrollView, context: Context) {}
}

private final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
    private let picture: UIImageView
    private var viewport = CGSize.zero
    init(image: UIImage) {
        picture = UIImageView(image: image)
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        addSubview(picture)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != viewport, bounds.width > 0, bounds.height > 0, let size = picture.image?.size {
            viewport = bounds.size
            setZoomScale(1, animated: false)
            let scale = min(viewport.width / size.width, viewport.height / size.height)
            picture.frame = CGRect(origin: .zero, size: CGSize(width: size.width * scale, height: size.height * scale))
            contentSize = picture.frame.size
            centerPicture()
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        }
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPicture() }
    private func centerPicture() {
        let x = max(0, (bounds.width - contentSize.width) / 2)
        let y = max(0, (bounds.height - contentSize.height) / 2)
        let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != inset { contentInset = inset }
    }
    @objc private func toggleZoom(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > 1 { setZoomScale(1, animated: true); return }
        let point = recognizer.location(in: picture)
        let width = bounds.width / 2.5
        let height = bounds.height / 2.5
        zoom(to: CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height), animated: true)
    }
}
