import Foundation
import ImageIO
import Notebook
import SwiftUI

struct NotebookPreviewVisualMediaView: View {
    let resource: NotebookMediaResource
    let store: NotebookMediaFileStore
    @State private var image: CGImage?
    @State private var unavailable = false

    private var accessibilityTitle: String {
        let title = resource.metadata.title ?? (resource.kind == .pdf ? "PDF" : "图片")
        if resource.kind == .pdf, let page = resource.metadata.pdfPageNumber {
            return "\(title)，第 \(page) 页"
        }
        return title
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1, orientation: .up)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(Text(accessibilityTitle))
            } else if unavailable {
                Label(resource.kind == .pdf ? "无法读取 PDF 页面" : "无法读取原图", systemImage: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
                    .accessibilityLabel(resource.kind == .pdf ? "正在载入 PDF" : "正在载入图片")
            }
        }
        .task(id: resource) {
            image = nil
            unavailable = false
            let next = await Self.thumbnail(resource: resource, from: store)
            guard !Task.isCancelled else { return }
            image = next
            unavailable = next == nil
        }
    }

    @concurrent private static func thumbnail(
        resource: NotebookMediaResource, from store: NotebookMediaFileStore
    ) async -> CGImage? {
        let kind = resource.kind
        guard kind == .image || kind == .pdf,
              case .found(let asset) = await store.resolve(resource.reference, kind: kind),
              asset.data.count <= NotebookVisualFileImport.maximumBytes,
              !Task.isCancelled else { return nil }
        if kind == .pdf {
            return (try? NotebookPDFPage(data: asset.data, number: resource.metadata.pdfPageNumber ?? 1))?.thumbnail(maximumSide: 1536)
        }
        guard let source = CGImageSourceCreateWithData(asset.data as CFData,
                  [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0, width <= NotebookVisualFileImport.maximumPixels / height else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }
}
