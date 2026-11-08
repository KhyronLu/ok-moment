import SwiftUI

struct HistoryScreen: View {
    @ObservedObject var capture: CaptureModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: CaptureRecord?
    var body: some View {
        NavigationStack {
            List(capture.records) { record in
                if let store = capture.store {
                    Button { selected = record } label: {
                        HStack(spacing: 14) {
                            CaptureThumbnail(record: record, store: store)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(record.recipeSnapshot.name)
                                Text(record.createdAt, format: .dateTime.month().day().hour().minute())
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("原图 + 可修改参数").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }.buttonStyle(.plain)
                }
            }
            .overlay {
                if capture.records.isEmpty {
                    ContentUnavailableView("还没有拍摄记录", systemImage: "camera", description: Text("拍下第一个 OK Moment。"))
                }
            }
            .scrollContentBackground(.hidden)
            .background(CameraPalette.background)
            .navigationTitle("全部照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .tint(CameraPalette.accent)
        .onChange(of: selected?.id) { _, id in
            if id == nil { Task { await capture.loadRecords() } }
        }
        .fullScreenCover(item: $selected) { record in
            if let store = capture.store { ReviewScreen(record: record, store: store, capture: capture) }
        }
    }
}

private struct CaptureThumbnail: View {
    let record: CaptureRecord
    let store: CaptureStore
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Rectangle().fill(.gray.opacity(0.25)).overlay(Image(systemName: "photo")) }
        }.frame(width: 52, height: 68).clipped().clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: try? JSONEncoder().encode(record.stack)) {
            guard let source = try? await store.original(for: record) else { return }
            image = try? await RenderWorker.shared.preview(source, recipe: record.recipeSnapshot, stack: record.stack, maxDimension: 180)
        }
    }
}
