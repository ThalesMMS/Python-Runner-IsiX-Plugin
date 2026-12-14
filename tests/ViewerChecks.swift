import Foundation
import IsiXPluginKit

@main
struct ViewerChecks {
    static func main() throws {
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        func path(_ name: String) -> URL { directory.appendingPathComponent(name) }
        let sources = [SourceShape(slice: 4, phase: 1, width: 3, height: 2, scalar: true),
                       SourceShape(slice: 5, phase: 1, width: 1, height: 1, scalar: false)]
        try """
        {"version":1,"series":{"currentSlice":4},"current":0,"images":[
          {"slice":4,"phase":1,"geometry":{"columns":3,"rows":2},"format":"float32",
           "dicom":{"Modality":"CT"},"rois":[{"name":"sample"}],"isSUV":false,"file":"copy.dcm"},
          {"slice":5,"phase":1,"geometry":{"columns":1,"rows":1},"format":"rgba8",
           "dicom":{},"rois":[],"isSUV":false}]}
        """.write(to: path("input.json"), atomically: true, encoding: .utf8)
        try [Float]([-1, 0, 1, 2, 3, 4]).withUnsafeBufferPointer { try Data(buffer: $0).write(to: path("0.pixels")) }
        try Data([255, 1, 2, 3]).write(to: path("1.pixels"))
        try Data([1, 2]).write(to: path("copy.dcm"))
        let script = path("test script.py")
        try """
        import isix
        i = isix.current
        assert i.dicom["Modality"] == "CT" and i.dicom_path.read_bytes() == bytes([1, 2])
        assert i.rois[0]["name"] == "sample" and i.phase == 1 and i.slice == 4
        assert list(isix.images[1].pixels()) == [255,1,2,3]
        assert isix.images[1].dicom_path is None
        i.add_roi("rectangle", [(0, 0), (2, 1)], "test")
        i.add_mask(v > 1 for v in i.pixels())
        i.derive(2 * v for v in i.pixels())
        """.write(to: script, atomically: true, encoding: .utf8)
        let runner = ProcessRunner(logLabel: nil)
        guard let python = PythonLocator.findPython3(runner: runner) else { throw BridgeError("Python 3 required") }
        let run = runner.run(executableURL: python, arguments: [
            "-I", "-B", project.appendingPathComponent("python_script/isix.py").path, directory.path, script.path
        ])
        guard run.terminationStatus == 0 else { throw BridgeError(run.combinedOutput) }
        let results = try ViewerResults(directory: directory, sources: sources)
        precondition(results.images.count == 1 && results.images[0].pixels.samples == [-2, 0, 2, 4, 6, 8])
        precondition(results.images[0].sourceSlice == 4 && results.images[0].sourcePhase == 1)
        precondition(results.rois.count == 2 && results.rois[0].kind == .rectangle && results.rois[0].slice == 4)
        precondition(results.rois[1].mask?.values == [0, 0, 0, 255, 255, 255])
        print("ok    Python to Swift: scalar, RGBA, DICOM, outline, mask and derived image")
        func reject(_ test: String) throws {
            do {
                _ = try ViewerResults(directory: directory, sources: sources)
                fatalError("Accepted " + test)
            } catch { print("ok    rejected " + test) }
        }
        try Data([0, 0]).write(to: path("0.derived"))
        try reject("truncated pixels")
        try [Float](repeating: .nan, count: 6).withUnsafeBufferPointer { try Data(buffer: $0).write(to: path("0.derived")) }
        try reject("non-finite pixels")
        try FileManager.default.removeItem(at: path("0.derived"))
        try FileManager.default.createSymbolicLink(at: path("0.derived"), withDestinationURL: path("0.pixels"))
        try reject("symlink")
        for json in [
            #"{"version":1,"derived":[-1],"rois":[]}"#,
            #"{"version":1,"derived":[1],"rois":[]}"#,
            #"{"version":1,"derived":[],"rois":[{"image":0,"name":"x","kind":"point","points":[[3,0]]}]}"#,
            #"{"version":1,"derived":[],"rois":[{"image":0,"name":"x","kind":"polygon","points":[[0,0]]}]}"#
        ] {
            try json.write(to: path("output.json"), atomically: true, encoding: .utf8)
            try reject(json)
        }
    }
}
