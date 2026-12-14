import Foundation
import IsiXPluginKit

/// A run is pinned to the original viewer, phase and slice even if focus changes.
struct ViewerBridge: Sendable {
    let viewerID: IsiXViewerID
    let series: IsiXSeriesSummary
    let wholePhase: Bool
    let includeFiles: Bool
    let helper: URL

    private struct Snapshot: Sendable {
        let image: IsiXImage
        let rois: [(IsiXROI, IsiXROIStatistics?)]
        let file: URL?
    }

    @MainActor private func snapshot(context: IsiXPluginContext, slice: Int) throws -> Snapshot {
        guard let viewer = try context.viewer(withID: viewerID), viewer.isOpen else {
            throw BridgeError("The source viewer closed.")
        }
        let image = try viewer.image(slice: slice, phase: series.currentPhase)
        guard image.slice == slice, image.phase == series.currentPhase,
              series.studyInstanceUID == nil || image.attributes.studyInstanceUID == nil ||
              series.studyInstanceUID == image.attributes.studyInstanceUID else {
            throw BridgeError("The source study changed.")
        }
        let rois = try viewer.rois(slice: slice, phase: series.currentPhase).map {
            ($0, try? viewer.statistics(of: $0.id))
        }
        var file: URL?
        if includeFiles, let uid = image.attributes.sopInstanceUID,
           let seriesUID = image.attributes.seriesInstanceUID {
            file = try context.database().images(withSOPInstanceUID: uid).first {
                $0.seriesInstanceUID == seriesUID && $0.studyInstanceUID == image.attributes.studyInstanceUID
                && $0.file?.isFileURL == true
            }?.file
        }
        return Snapshot(image: image, rois: rois, file: file)
    }

    private func write(_ snapshot: Snapshot, index: Int, directory: URL,
                       copies: inout [URL: String]) throws -> (SourceShape, [String: Any]) {
        let image = snapshot.image
        let g = image.geometry, a = image.attributes
        let path = directory.appendingPathComponent("\(index).pixels")
        let scalar: Bool
        switch image.pixels {
        case .float32(let pixels):
            scalar = true
            try pixels.withUnsafeBufferPointer { try Data(buffer: $0).write(to: path) }
        case .rgba8(let pixels):
            scalar = false
            try pixels.withUnsafeBufferPointer { try Data(buffer: $0).write(to: path) }
        @unknown default: throw BridgeError("Unsupported pixel format.")
        }
        let shape = SourceShape(slice: image.slice, phase: image.phase, width: g.columns, height: g.rows, scalar: scalar)
        func xyz(_ v: IsiXVector3) -> [Double] { [v.x, v.y, v.z] }
        let geometry: [String: Any] = [
            "columns": g.columns, "rows": g.rows, "columnSpacing": g.columnSpacing, "rowSpacing": g.rowSpacing,
            "position": xyz(g.imagePosition), "orientation": g.imageOrientation,
            "sliceThickness": g.sliceThickness, "sliceInterval": g.sliceInterval, "sliceLocation": g.sliceLocation
        ]
        var dicom: [String: Any] = [
            "Rows": g.rows, "Columns": g.columns, "PixelSpacing": [g.rowSpacing, g.columnSpacing],
            "ImagePositionPatient": xyz(g.imagePosition), "ImageOrientationPatient": g.imageOrientation,
            "SliceThickness": g.sliceThickness, "SliceLocation": g.sliceLocation,
            "RescaleSlope": a.rescaleSlope, "RescaleIntercept": a.rescaleIntercept
        ]
        dicom["Modality"] = a.modality
        dicom["StudyInstanceUID"] = a.studyInstanceUID
        dicom["SeriesInstanceUID"] = a.seriesInstanceUID
        dicom["SOPInstanceUID"] = a.sopInstanceUID
        dicom["EchoTime"] = a.echoTime
        dicom["RepetitionTime"] = a.repetitionTime
        let rois = snapshot.rois.map { roi, stats -> [String: Any] in
            var item: [String: Any] = [
                "id": roi.id.description, "kind": String(describing: roi.kind), "name": roi.name,
                "comment": roi.comment, "selected": roi.isSelected, "showsTextBox": roi.showsTextBox,
                "points": roi.points.map { [$0.x, $0.y] }, "patientPoints": roi.patientPoints.map(xyz)
            ]
            if let stats {
                var values = ["mean": stats.mean, "standardDeviation": stats.standardDeviation,
                              "minimum": stats.minimum, "maximum": stats.maximum, "sum": stats.sum]
                values["area"] = stats.area
                values["length"] = stats.length
                item["statistics"] = values.filter { $0.value.isFinite }
            }
            return item
        }
        var metadata: [String: Any] = ["slice": image.slice, "phase": image.phase, "geometry": geometry,
                                       "format": scalar ? "float32" : "rgba8", "dicom": dicom,
                                       "isSUV": a.isSUV, "rois": rois]
        metadata["acquisitionDate"] = a.acquisitionDate?.ISO8601Format()
        if let file = snapshot.file {
            if copies[file] == nil {
                let name = "\(index).dcm"
                try FileManager.default.copyItem(at: file.resolvingSymlinksInPath(), to: directory.appendingPathComponent(name))
                copies[file] = name
            }
            metadata["file"] = copies[file]
        }
        return (shape, metadata)
    }

    func run(context: IsiXPluginContext, progress: IsiXTaskProgress, script: URL, python: URL) async throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        var sources: [SourceShape] = []
        var versions: [IsiXImageVersion] = []
        var metadata: [[String: Any]] = []
        var copies: [URL: String] = [:]
        guard (0..<series.sliceCount).contains(series.currentSlice) else {
            throw BridgeError("No current image.")
        }
        let range = wholePhase ? 0..<series.sliceCount : series.currentSlice..<(series.currentSlice + 1)
        for (index, slice) in range.enumerated() {
            guard !progress.isCancelled else { throw CancellationError() }
            progress.report(0.4 * Double(index) / Double(range.count), message: "Reading slice \(slice + 1)")
            let input = try await snapshot(context: context, slice: slice)
            let (shape, item) = try write(input, index: index, directory: directory, copies: &copies)
            sources.append(shape)
            versions.append(input.image.version)
            metadata.append(item)
        }
        let summary: [String: Any] = ["sliceCount": series.sliceCount, "phaseCount": series.phaseCount,
                                      "currentSlice": series.currentSlice, "currentPhase": series.currentPhase]
        let input: [String: Any] = ["version": 1, "current": series.currentSlice - range.lowerBound,
                                    "series": summary, "images": metadata]
        guard JSONSerialization.isValidJSONObject(input) else {
            throw BridgeError("The source has non-finite geometry, DICOM attributes or ROI coordinates.")
        }
        try JSONSerialization.data(withJSONObject: input).write(to: directory.appendingPathComponent("input.json"))
        guard !progress.isCancelled else { throw CancellationError() }
        progress.report(0.4, message: "Running \(script.lastPathComponent)")
        let output = await PythonRunnerPlugin.execute(python, ["-I", "-B", helper.path, directory.path, script.path],
                                                       progress: progress)
        let text = try PythonRunnerPlugin.message(output)
        guard !progress.isCancelled else { throw CancellationError() }
        progress.report(0.9, message: "Checking results")
        let results = try ViewerResults(directory: directory, sources: sources)
        if !results.images.isEmpty || !results.rois.isEmpty {
            try await apply(results, versions: versions, context: context, progress: progress)
            return text + "\nDerived images: \(results.images.count) · New ROIs: \(results.rois.count)"
        }
        return text
    }

    @MainActor private func apply(_ results: ViewerResults, versions: [IsiXImageVersion],
                                  context: IsiXPluginContext, progress: IsiXTaskProgress) throws {
        guard let viewer = try context.viewer(withID: viewerID), viewer.isOpen else {
            throw BridgeError("Source viewer closed. Results discarded.")
        }
        for version in versions {
            guard !progress.isCancelled else { throw CancellationError() }
            guard try viewer.image(slice: version.slice, phase: version.phase).version == version else {
                throw BridgeError("Source image changed. Results discarded.")
            }
        }
        var added: [IsiXROIID] = []
        do {
            for draft in results.rois {
                guard !progress.isCancelled else { throw CancellationError() }
                added.append(try viewer.addROI(draft).id)
            }
            guard !progress.isCancelled else { throw CancellationError() }
            if !results.images.isEmpty {
                _ = try viewer.openDerivedSeries(IsiXDerivedSeries(images: results.images))
            }
        } catch {
            var failed = false
            for id in added.reversed() {
                do { try viewer.removeROI(id) } catch { failed = true }
            }
            if failed { throw BridgeError("Result failed. Some new ROIs could not be removed.") }
            throw error
        }
        if !added.isEmpty { viewer.setNeedsDisplay() }
    }
}
