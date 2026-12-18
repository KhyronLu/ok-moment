import SwiftUI

/// A session-scoped print bench. Original stack and camera preferences remain read-only.
struct FilmProofSheet: View {
    let record: CaptureRecord
    let current: UIImage
    let store: CaptureStore
    @ObservedObject var capture: CaptureModel
    @Environment(\.dismiss) private var dismiss

    private let stocks: [CameraRecipe]
    @State private var stock: CameraRecipe
    @State private var exposure = FilmProof.Exposure.single
    @State private var source: (effect: FilmProof.Exposure, data: Data)?
    @State private var thumbnails: [String: UIImage] = [:]
    @State private var printImage: (proof: FilmProof, image: UIImage)?
    @State private var comparing = true
    @State private var split: CGFloat = 0.5
    @State private var saving = false
    @State private var saved: FilmProof?
    @State private var loadError: String?
    @State private var previewError: String?
    @State private var saveError: String?
    @State private var retry = 0

    init(record: CaptureRecord, current: UIImage, store: CaptureStore, capture: CaptureModel) {
        self.record = record
        self.current = current
        self.store = store
        self.capture = capture
        let choices = FilmProof.stocks(for: record, library: capture.recipes)
        stocks = choices
        _stock = State(initialValue: choices.dropFirst().first(where: { !$0.isOriginal }) ?? record.recipeSnapshot)
    }

    private var proof: FilmProof { FilmProof(recipe: stock, exposure: exposure) }
    private var ready: Bool { source?.effect == exposure && printImage?.proof == proof }
    private var message: String {
        if saving { return "正在冲印静态照片…" }
        if saved == proof { return "已另存到系统相册，本卷原片保留" }
        switch exposure {
        case .single: return "沿用本卷调色与构图，另存一张静态照片"
        case .silk: return "适合流水与云雾 · 从实况合成，最长边不超过 1920 像素"
        case .trails: return "适合车灯与烟花 · 从实况合成，最长边不超过 1920 像素"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        .background(CameraPalette.panel, in: Circle())
                }
                .accessibilityLabel("关闭试印")
                Spacer()
                Text(record.isLive ? "胶片试印与慢门" : "胶片试印")
                    .font(.headline)
                Spacer()
                Button { comparing.toggle() } label: {
                    Image(systemName: "rectangle.split.2x1")
                        .foregroundStyle(comparing ? CameraPalette.background : CameraPalette.accent)
                        .frame(width: 44, height: 44)
                        .background(comparing ? CameraPalette.accent : CameraPalette.panel, in: Circle())
                }
                .accessibilityLabel(comparing ? "查看完整试印" : "对比当前成片")
            }
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            GeometryReader { proxy in
                let wide = proxy.size.width > proxy.size.height + 68 && proxy.size.width >= 540
                if wide {
                    HStack(spacing: 0) {
                        controls(grid: proxy.size.width >= 710 && proxy.size.height >= 400)
                            .frame(width: min(332, proxy.size.width * 0.46))
                        previewCanvas
                    }
                } else {
                    VStack(spacing: 0) {
                        previewCanvas
                        controls(grid: false)
                    }
                }
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .background(CameraPalette.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .foregroundStyle(CameraPalette.textPrimary)
        .buttonStyle(TactileControlButtonStyle(pressedScale: 0.96))
        .tint(CameraPalette.accent)
        .task(id: "\(exposure.rawValue)-\(retry)") { await prepare(exposure) }
        .task(id: source?.effect == exposure ? proof : nil) {
            guard let source, source.effect == exposure else { return }
            await preview(proof, data: source.data)
        }
        .alert("试印未保存", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("知道了") { saveError = nil }
        } message: { Text(saveError ?? "") }
    }

    @ViewBuilder private var canvas: some View {
        if let error = loadError ?? previewError {
            VStack(spacing: 12) {
                Text(error).font(.subheadline).multilineTextAlignment(.center)
                Button("重新试印") { retry += 1 }.foregroundStyle(CameraPalette.accent)
            }
        } else if ready, let image = printImage?.image {
            GeometryReader { proxy in
                let scale = min(proxy.size.width / image.size.width, proxy.size.height / image.size.height)
                let width = max(1, image.size.width * scale)
                let height = max(1, image.size.height * scale)
                ZStack {
                    Image(uiImage: image).resizable().frame(width: width, height: height)
                    if comparing {
                        Image(uiImage: current).resizable().scaledToFill()
                            .frame(width: width, height: height).clipped()
                            .mask(alignment: .leading) { Rectangle().frame(width: width * split) }
                        HStack {
                            badge("本卷 · " + record.recipeSnapshot.shortCode).opacity(split > 0.24 ? 1 : 0)
                            Spacer()
                            badge("试印 · " + stock.shortCode).opacity(split < 0.76 ? 1 : 0)
                        }
                        .padding(9)
                        .frame(maxHeight: .infinity, alignment: .top)
                        ZStack {
                            Rectangle().fill(.white).frame(width: 1.5)
                            Image(systemName: "chevron.left.chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 34, height: 34)
                                .background(.black.opacity(0.72), in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        }
                        .shadow(radius: 3)
                        .position(x: split * width, y: height / 2)
                    }
                }
                .frame(width: width, height: height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { location in
                    guard comparing else { return }
                    split = min(1, max(0, location.location.x / width))
                })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(comparing ? "左侧本卷，右侧试印，拖动比较" : "试印成片")
                .accessibilityValue(comparing ? "本卷 \(Int(split * 100))%" : stock.name)
                .accessibilityAdjustableAction { direction in
                    split = min(1, max(0, split + (direction == .increment ? 0.1 : -0.1)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ProgressView(exposure == .single ? "正在试印…" : "正在对齐实况画面…")
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 9).frame(height: 23)
            .background(.black.opacity(0.65), in: Capsule())
    }

    private var previewCanvas: some View {
        canvas
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }

    private func controls(grid: Bool) -> some View {
        VStack(spacing: 12) {
            if record.isLive {
                Picker("实况合成", selection: $exposure) {
                    ForEach(FilmProof.Exposure.allCases, id: \.rawValue) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
            }
            if grid {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                    stockButtons
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { stockButtons }
                        .padding(.horizontal, 16)
                }
                .clipped()
            }
            footer
        }
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var stockButtons: some View {
        ForEach(stocks) { item in
            let selected = item.id == stock.id
            Button {
                stock = item
                CameraHaptics.selection()
            } label: {
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 8).fill(CameraPalette.panel)
                        .frame(width: 66, height: 72)
                        .overlay {
                            if let thumb = thumbnails[item.id] {
                                Image(uiImage: thumb).resizable().scaledToFill()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                            selected ? CameraPalette.accent : CameraPalette.hairline,
                            lineWidth: selected ? 2.5 : 0.5))
                    Text(item.id == record.recipeSnapshot.id ? "本卷" : item.shortCode)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(selected ? CameraPalette.accent : CameraPalette.textSecondary)
                }
            }
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stock.name).font(.system(size: 15, weight: .semibold))
                Text(message).font(.system(size: 11.5))
                    .foregroundStyle(CameraPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(PhotoExportFormat.allCases) { format in
                    Button("另存 \(format.title)") { save(proof, format: format) }
                }
            } label: {
                HStack(spacing: 6) {
                    if saving { ProgressView().tint(CameraPalette.background) }
                    else { Image(systemName: saved == proof ? "checkmark" : "square.and.arrow.down") }
                    Text(saving ? "冲印中" : "另存")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(CameraPalette.background)
                .frame(width: 101, height: 46)
                .background(CameraPalette.accent, in: Capsule())
            }
            .disabled(!ready || !capture.canMutateRecord(record.id))
            .opacity(ready ? 1 : 0.5)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
    }

    private func prepare(_ effect: FilmProof.Exposure) async {
        source = nil
        printImage = nil
        thumbnails.removeAll()
        previewError = nil
        loadError = nil
        do {
            let data = try await FilmProof.source(for: record, stack: record.stack, store: store,
                                                  exposure: effect, maxDimension: 1280)
            try Task.checkCancellation()
            source = (effect, data)
            // Only one set of source pixels per mode. Thumbnails serialize with large previews.
            for item in stocks {
                try Task.checkCancellation()
                let draft = FilmProof(recipe: item, exposure: effect)
                let image = try? await RenderWorker.shared.preview(data, recipe: item,
                                    stack: draft.stack(from: record.stack), maxDimension: 176)
                try Task.checkCancellation()
                thumbnails[item.id] = image
            }
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func preview(_ draft: FilmProof, data: Data) async {
        previewError = nil
        do {
            let result = try await RenderWorker.shared.preview(data, recipe: draft.recipe,
                                          stack: draft.stack(from: record.stack), maxDimension: 1280)
            try Task.checkCancellation()
            printImage = (draft, result)
        } catch {
            if !Task.isCancelled { previewError = error.localizedDescription }
        }
    }

    private func save(_ draft: FilmProof, format: PhotoExportFormat) {
        guard !saving, ready else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await capture.requestExport(record, format: format, live: false, proof: draft)
                saved = draft
                CameraHaptics.selection()
            } catch { saveError = error.localizedDescription }
        }
    }
}
