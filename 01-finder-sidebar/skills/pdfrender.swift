// Renders PDF pages to PNG/JPG.
// Usage: pdfrender.swift <pdf> <outdir> <png|jpg> <dpi> [pages: 5 or 1-3,7]
import Foundation
import PDFKit
import AppKit

let args = CommandLine.arguments
guard args.count >= 5,
      let doc = PDFDocument(url: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write(Data("用法错误或无法打开 PDF\n".utf8))
    exit(1)
}
let outDir = URL(fileURLWithPath: args[2], isDirectory: true)
let format = args[3]
let dpi = Double(args[4]) ?? 150
let scale = dpi / 72.0

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func pageIndexes(_ spec: String?, pageCount: Int) -> [Int] {
    guard let spec, !spec.isEmpty else { return Array(0..<pageCount) }
    var result: [Int] = []
    for rawPart in spec.split(separator: ",") {
        let part = rawPart.trimmingCharacters(in: .whitespaces)
        let pages: [Int]
        if part.contains("-") {
            let bounds = part.split(separator: "-", maxSplits: 1)
            guard bounds.count == 2,
                  let start = Int(bounds[0].trimmingCharacters(in: .whitespaces)),
                  let end = Int(bounds[1].trimmingCharacters(in: .whitespaces)),
                  start <= end else { fail("无效页码范围：\(spec)") }
            pages = Array(start...end)
        } else {
            guard let page = Int(part) else { fail("无效页码范围：\(spec)") }
            pages = [page]
        }
        for page in pages {
            guard page >= 1, page <= pageCount else {
                fail("页码 \(page) 超出范围（PDF 共 \(pageCount) 页）")
            }
            let index = page - 1
            if !result.contains(index) { result.append(index) }
        }
    }
    guard !result.isEmpty else { fail("没有指定任何页面") }
    return result
}

let indexes = pageIndexes(args.count >= 6 ? args[5] : nil, pageCount: doc.pageCount)

guard dpi.isFinite, dpi > 0 else { fail("无效 DPI") }
for i in indexes {
    autoreleasepool {
        guard let page = doc.page(at: i) else { fail("无法读取第 \(i + 1) 页") }
        let bounds = page.bounds(for: .mediaBox)
        // NSImage.lockFocus uses the display backing scale. A 2x display
        // otherwise quadruples the pixel count and memory required for OCR.
        let width = ceil(bounds.width * dpi / 72)
        let height = ceil(bounds.height * dpi / 72)
        guard width > 0, height > 0, width < CGFloat(Int32.max), height < CGFloat(Int32.max),
              let ctx = CGContext(data: nil, width: Int(width), height: Int(height),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            fail("无法创建页面位图，请降低 DPI")
        }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        guard let image = ctx.makeImage() else { fail("无法渲染第 \(i + 1) 页") }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = bounds.size
        let type: NSBitmapImageRep.FileType = format == "jpg" ? .jpeg : .png
        let properties: [NSBitmapImageRep.PropertyKey: Any] = format == "jpg" ? [.compressionFactor: 0.9] : [:]
        guard let data = rep.representation(using: type, properties: properties) else {
            fail("无法编码第 \(i + 1) 页")
        }
        let name = String(format: "page_%03d.%@", i + 1, format)
        do { try data.write(to: outDir.appendingPathComponent(name), options: .atomic) }
        catch { fail("页面写入失败：\(error.localizedDescription)") }
    }
}
print("rendered \(indexes.count) pages")
