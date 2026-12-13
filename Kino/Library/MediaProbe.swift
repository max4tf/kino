import Foundation

enum MediaProbe {
    static var ffmpegURL: URL? {
        var candidates: [URL] = []
        if let bundled = Bundle.main.url(forResource: "ffmpeg", withExtension: nil) {
            candidates.append(bundled)
        }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/ffmpeg"))
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func analyze(_ url: URL, thumbnailTo output: URL) async -> (duration: Double?, hasThumbnail: Bool) {
        guard let ffmpeg = ffmpegURL else { return (nil, false) }

        guard url.pathExtension.lowercased() == "iso" else {
            return await probe(ffmpeg, input: url.path, output: output)
        }

        let attachment = await MediaImporter.attachImage(url)
        guard let mounts = attachment.mountPoints, !mounts.isEmpty else { return (nil, false) }
        var result: (duration: Double?, hasThumbnail: Bool) = (nil, false)
        let titles = mounts.flatMap { MediaImporter.titleSets(in: $0) }
        if let main = titles.max(by: { $0.size < $1.size }), !MediaImporter.isScrambled(main.vobs[0]) {
            let input = "concat:" + main.vobs.map { $0.path }.joined(separator: "|")
            result = await probe(ffmpeg, input: input, output: output)
        }
        await MediaImporter.detach(attachment.devices, mountPoints: mounts)
        return result
    }

    private static func probe(_ ffmpeg: URL, input: String, output: URL) async -> (duration: Double?, hasThumbnail: Bool) {
        let info = await MediaImporter.capture(ffmpeg, ["-hide_banner", "-nostdin", "-i", input])
        let duration = MediaImporter.parseDuration(info)
        let position = max((duration ?? 10) * 0.2, 1)
        let success = await MediaImporter.runTool(ffmpeg, [
            "-hide_banner", "-nostdin", "-y",
            "-ss", String(format: "%.1f", position),
            "-i", input,
            "-frames:v", "1",
            "-vf", "scale=1280:-2",
            "-q:v", "3",
            output.path
        ])
        return (duration, success && FileManager.default.fileExists(atPath: output.path))
    }
}
