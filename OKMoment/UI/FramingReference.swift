import ImageIO
import PhotosUI
import SwiftUI

/// Only the main viewfinder's two leaf views observe this. Never publish a reference into
/// FrameStore, the external display, analysis, a Gemini request, or a capture stack.
@MainActor
final class FramingReference: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published var opacity = 0.4
    @Published var visible = true
    private(set) var recordID: UUID?

    func pin(_ image: UIImage, id: UUID? = nil) {
        recordID = id
        visible = true
        self.image = image
    }

    func clear() {
        recordID = nil
        image = nil
        visible = true
    }

    func use(_ record: CaptureRecord, store: CaptureStore) async throws {
        let data = try await FilmProof.source(for: record, stack: record.stack, store: store,
                                              exposure: .single, maxDimension: 1440)
        var stack = record.stack
        // A paper border would shrink the photographed scene and spoil registration.
        stack.tweaks.removeValue(forKey: DarkroomFrameStyle.key)
        let reference = try await RenderWorker.shared.preview(data, recipe: record.recipeSnapshot,
                                                              stack: stack, maxDimension: 1440)
        try Task.checkCancellation()
        pin(reference, id: record.id)
    }

    nonisolated static func downsample(_ data: Data) async throws -> UIImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1440,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw PipelineError.invalidImage }
        return UIImage(cgImage: image)
    }
}

struct FramingImage: View {
    @ObservedObject var reference: FramingReference
    let size: CGSize

    var body: some View {
        if reference.visible, let image = reference.image {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: size.width, height: size.height).clipped()
                .opacity(reference.opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

struct FramingControls: View {
    @ObservedObject var reference: FramingReference

    var body: some View {
        if reference.image != nil {
            HStack(spacing: 0) {
                Button { reference.visible.toggle() } label: {
                    Image(systemName: reference.visible ? "eye" : "eye.slash")
                        .frame(width: 42, height: 42)
                }
                .accessibilityLabel(reference.visible ? "暂时隐藏参考图" : "显示参考图")
                if reference.visible {
                    Slider(value: $reference.opacity, in: 0.1...0.85, step: 0.05)
                        .tint(CameraPalette.accent)
                        .frame(maxWidth: 106)
                        .accessibilityLabel("复拍参考图不透明度")
                        .accessibilityValue("\(Int((reference.opacity * 100).rounded()))%")
                    Text("\(Int((reference.opacity * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .padding(.leading, 6)
                } else {
                    Text("复拍已隐藏").font(.caption)
                }
                Button { reference.clear() } label: {
                    Image(systemName: "xmark").frame(width: 42, height: 42)
                }
                .accessibilityLabel("结束同位复拍")
            }
            .font(.system(size: 14, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(CameraPalette.accent)
            .background(.black.opacity(0.68), in: Capsule())
            .padding(.horizontal, 6)
        }
    }
}

struct FramingSettings: View {
    @ObservedObject var reference: FramingReference
    let latest: CaptureRecord?
    let store: CaptureStore?
    @State private var selection: PhotosPickerItem?
    @State private var loadingLatest = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let image = reference.image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 30, height: 38).clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    Image(systemName: "square.on.square.dashed").foregroundStyle(CameraPalette.accent)
                        .frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("同位复拍").font(.system(size: 14.5, weight: .medium))
                    Text("参考图叠在主取景器上，可调透明度。只在本次使用，不会拍进照片。")
                        .font(.system(size: 11.5)).foregroundStyle(CameraPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if selection != nil || loadingLatest {
                    ProgressView()
                } else if reference.image != nil {
                    Button("移除") { reference.clear() }.foregroundStyle(CameraPalette.accent)
                }
            }
            HStack(spacing: 8) {
                Button { loadingLatest = true } label: {
                    Text("本卷最近一张")
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(CameraPalette.panel, in: Capsule())
                }
                .disabled(latest == nil || store == nil)
                .opacity(latest == nil ? 0.4 : 1)
                PhotosPicker(selection: $selection, matching: .images) {
                    Text("从相册选图")
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(CameraPalette.accentSoft, in: Capsule())
                }
            }
            .disabled(selection != nil || loadingLatest)
            .foregroundStyle(CameraPalette.accent)
            .padding(.leading, 40)
            if let message { Text(message).font(.caption).foregroundStyle(.orange) }
        }
        .font(.system(size: 12, weight: .semibold))
        .buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.vertical, 13)
        .task(id: selection) {
            guard let selection else { return }
            defer { self.selection = nil }
            message = nil
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else { throw PipelineError.invalidImage }
                let image = try await FramingReference.downsample(data)
                try Task.checkCancellation()
                reference.pin(image)
            } catch {
                if !Task.isCancelled { message = "参考图无法读取，请换一张照片。" }
            }
        }
        .task(id: loadingLatest) {
            guard loadingLatest, let latest, let store else { return }
            defer { loadingLatest = false }
            message = nil
            do { try await reference.use(latest, store: store) }
            catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }
}
