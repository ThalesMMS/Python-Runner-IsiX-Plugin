import Foundation
import IsiXPluginKit

struct BridgeError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct SourceShape: Sendable {
    let slice, phase, width, height: Int
    let scalar: Bool
}

/// Output paths are implied by validated indices. A script cannot redirect
/// the viewer to a file by putting a path in its response.
struct ViewerResults: Sendable {
    private struct Manifest: Decodable {
        struct ROI: Decodable {
            let image: Int
            let kind, name: String
            let points: [[Double]]
        }
        let version: Int
        let derived: [Int]
        let rois: [ROI]
    }
    var images: [IsiXDerivedImage] = []
    var rois: [IsiXROIDraft] = []

    init(directory: URL, sources: [SourceShape]) throws {
        let invalid = BridgeError("Invalid Python result. Check image dimensions, ROI type and coordinates.")
        var remaining = 1024 * 1024 * 1024
        func read(_ name: String, size: Int? = nil) throws -> Data {
            let url = directory.appendingPathComponent(name)
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw BridgeError("Missing Python result: " + name) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_size > 0, info.st_size <= remaining,
                  size.map({ $0 == info.st_size }) ?? (info.st_size <= 8 * 1024 * 1024),
                  let data = try handle.read(upToCount: Int(info.st_size) + 1),
                  data.count == info.st_size else { throw invalid }
            remaining -= data.count
            return data
        }
        let result = try JSONDecoder().decode(Manifest.self, from: read("output.json"))
        guard result.version == 1, Set(result.derived).count == result.derived.count,
              result.rois.count <= 4096 else { throw invalid }
        for index in result.derived {
            guard sources.indices.contains(index), sources[index].scalar else { throw invalid }
            let source = sources[index]
            let data = try read("\(index).derived", size: source.width * source.height * 4)
            var values = [Float](repeating: 0, count: source.width * source.height)
            _ = values.withUnsafeMutableBytes { data.copyBytes(to: $0) }
            guard values.allSatisfy(\.isFinite) else { throw invalid }
            let buffer = try IsiXPixelBuffer(width: source.width, height: source.height, samples: values)
            images.append(IsiXDerivedImage(sourceSlice: source.slice, sourcePhase: source.phase, pixels: buffer))
        }
        for (index, roi) in result.rois.enumerated() {
            guard sources.indices.contains(roi.image), roi.name.utf8.count <= 1024 else { throw invalid }
            let source = sources[roi.image]
            let points = try roi.points.map { pair -> IsiXPixelPoint in
                guard pair.count == 2, pair[0] >= 0, pair[0] < Double(source.width),
                      pair[1] >= 0, pair[1] < Double(source.height) else { throw invalid }
                return IsiXPixelPoint(x: pair[0], y: pair[1])
            }
            let kind: IsiXROIKind
            switch (roi.kind, points.count) {
            case ("point", 1): kind = .point
            case ("line", 2): kind = .line
            case ("rectangle", 2): kind = .rectangle
            case ("oval", 2): kind = .oval
            case ("polygon", 3...): kind = .polygon
            case ("polyline", 2...): kind = .polyline
            case ("brush", 0):
                let data = try read("\(index).mask", size: source.width * source.height)
                guard data.contains(where: { $0 != 0 }) else { throw invalid }
                let mask = try IsiXROIMask(width: source.width, height: source.height, values: Array(data))
                rois.append(IsiXROIDraft(mask: mask, name: roi.name, slice: source.slice, phase: source.phase))
                continue
            default: throw invalid
            }
            rois.append(IsiXROIDraft(kind: kind, points: points, name: roi.name, slice: source.slice, phase: source.phase))
        }
    }
}
