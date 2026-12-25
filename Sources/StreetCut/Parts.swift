import AVFoundation
import CryptoKit

extension MP4 {
    /// Everything needed to repeat an export, also after the app was closed.
    struct Job:Codable {
        let cut:Cut
        let settings:Settings
        let destination:URL
        let width:Int
        let codec:Codec

        /// Hidden folder beside the movie, always the same for the same file name.
        var folder:URL {
            destination.deletingLastPathComponent()
                .appendingPathComponent(".StreetCut-"+MP4.digest([destination.lastPathComponent]))
        }
    }

    /// A stretch of the timeline encoded on its own: footage or one photo.
    struct Piece {
        let movie:Media
        let start:Int
        let count:Int
        var shot:Shot?
    }
    /// Cuts at each photo, and at most every minute in between.
    static func pieces(_ cut:Cut)->[Piece] {
        guard let rate = cut.rate else {return []}
        let limit = Int((60*rate.value).rounded())
        var list = [Piece]()
        for seg in cut.segments {
            var at = seg.start
            func footage(_ end:Int) {
                while at < end {
                    let n = min(limit,end-at)
                    list.append(Piece(movie:seg.movie,start:at,count:n))
                    at += n
                }
            }
            for shot in seg.shots {
                footage(shot.frame)
                var shown = shot
                shown.end = min(shot.end,seg.end)
                guard shown.end > at else {continue}
                list.append(Piece(movie:seg.movie,start:at,count:shown.end-at,shot:shown))
                at = shown.end
            }
            footage(seg.end)
        }
        return list
    }

    static func digest(_ parts:[String])->String {
        SHA256.hash(data:Data(parts.joined(separator:"\u{1f}").utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
    }
    /// Path, size and date: enough to notice a photo developed again.
    static func stamp(_ url:URL)->String {
        let real = url.resolvingSymlinksInPath()
        let info = try? FileManager.default.attributesOfItem(atPath:real.path)
        let date = (info?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(real.path)|\((info?[.size] as? NSNumber)?.int64Value ?? -1)|\(date)"
    }

    /// Interrupted exports, remembered between launches.
    enum Pending {
        private static let key = "interruptedExports"
        static let plan = "progetto.json"
        private static var paths:[String] {
            get {UserDefaults.standard.stringArray(forKey:key) ?? []}
            set {UserDefaults.standard.set(newValue,forKey:key)}
        }
        static func add(_ job:Job) {
            paths = paths.filter{$0 != job.folder.path}+[job.folder.path]
        }
        static func forget(_ job:Job) {paths = paths.filter{$0 != job.folder.path}}
        /// The most recent one still on disk. A missing external drive keeps its place in the list.
        static func latest()->Job? {
            for path in paths.reversed() {
                if let data = try? Data(contentsOf:URL(fileURLWithPath:path).appendingPathComponent(plan)),
                   let job = try? JSONDecoder().decode(Job.self,from:data), job.folder.path == path {return job}
            }
            return nil
        }
        static func size(_ job:Job)->Int64 {
            let files = (try? FileManager.default.contentsOfDirectory(at:job.folder,includingPropertiesForKeys:[.fileSizeKey])) ?? []
            return files.reduce(0){$0+Int64((try? $1.resourceValues(forKeys:[.fileSizeKey]))?.fileSize ?? 0)}
        }
        /// After an interruption keeps only the finished parts and the plan. Without parts nothing stays.
        static func tidy(_ job:Job) {
            let fm = FileManager.default
            guard let files = try? fm.contentsOfDirectory(atPath:job.folder.path) else {return}
            let parts = files.filter{$0.wholeMatch(of:#/[0-9a-f]{24}\.mov/#) != nil}
            if parts.isEmpty {try? fm.removeItem(at:job.folder);return}
            for file in files where file != plan && !parts.contains(file) {
                try? fm.removeItem(at:job.folder.appendingPathComponent(file))
            }
        }
        static func delete(_ job:Job) throws {
            if FileManager.default.fileExists(atPath:job.folder.path) {try FileManager.default.removeItem(at:job.folder)}
            forget(job)
        }
    }

    /// Colour description of a movie, in FFmpeg names. HD without one is BT.709.
    struct Tint:Equatable {
        var matrix = "bt709", primaries = "bt709", transfer = "bt709"
        var tags:String {"setparams=range=tv:colorspace=\(matrix == "bt2020" ? "bt2020nc":matrix):color_primaries=\(primaries):color_trc=\(transfer)"}

        static func read(_ url:URL) async throws -> Tint {
            var tint = Tint()
            guard let track = try await AVURLAsset(url:url).loadTracks(withMediaType:.video).first,
                  let format = try await track.load(.formatDescriptions).first else {return tint}
            func value(_ key:CFString)->String {CMFormatDescriptionGetExtension(format,extensionKey:key) as? String ?? ""}
            let matrix = value(kCMFormatDescriptionExtension_YCbCrMatrix)
            if matrix.contains("601") {tint.matrix = "smpte170m"} else if matrix.contains("2020") {tint.matrix = "bt2020"}
            let primaries = value(kCMFormatDescriptionExtension_ColorPrimaries)
            tint.primaries = ["EBU_3213":"bt470bg","SMPTE_C":"smpte170m","P3_D65":"smpte432","ITU_R_2020":"bt2020"][primaries] ?? "bt709"
            let transfer = value(kCMFormatDescriptionExtension_TransferFunction)
            if transfer.contains("HLG") {tint.transfer = "arib-std-b67"} else if transfer.contains("2084") {tint.transfer = "smpte2084"}
            return tint
        }
    }

    /// Decoder parameters of an encoded piece, nil if the file is not complete.
    /// Pieces can be joined without encoding again only when these are identical.
    static func signature(_ url:URL,_ count:Int,_ rate:FrameRate) async -> Data? {
        guard let track = try? await AVURLAsset(url:url).loadTracks(withMediaType:.video).first,
              let length = try? await track.load(.timeRange).duration.seconds, abs(length*rate.value-Double(count)) < 0.5,
              let format = try? await track.load(.formatDescriptions).first,
              let atoms = CMFormatDescriptionGetExtension(format,extensionKey:kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String:Any]
        else {return nil}
        return (atoms["hvcC"] ?? atoms["avcC"]) as? Data
    }
}
