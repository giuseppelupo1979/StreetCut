import AppKit

enum MP4 {
    enum Codec:String,CaseIterable,Codable {
        case h264 = "H.264 (AVC)"
        case h265 = "H.265 (HEVC)"

        /// Video bitrate in Mbit/s. Chosen by VMAF on a real GO Ultra walk at 25 fps
        /// (average about 97 in 4K) and scaled sublinearly with the frame rate.
        func megabits(width:Int,fps:Double)->Double {
            let base:Double
            switch (width,self) {
            case (3840,.h265): base = 60
            case (3840,.h264): base = 100
            case (_,.h265): base = 24
            case (_,.h264): base = 36
            }
            return base*sqrt(fps/25)
        }
        var hardware:String {self == .h264 ? "h264_videotoolbox" : "hevc_videotoolbox"}
        /// The Mac media engine is several times faster. The software encoder is used
        /// only when this FFmpeg was built without VideoToolbox.
        func encoder(width:Int,fps:Double,fast:Bool)->[String] {
            let rate = Int((megabits(width:width,fps:fps)*1000).rounded())
            let limits = ["-b:v","\(rate)k","-maxrate","\(rate*8/5)k","-bufsize","\(rate*2)k","-g",String(Int((fps*2).rounded()))]
            if fast {return ["-c:v",hardware,"-allow_sw","1"]+limits}
            // Without B-frames: they would shift the times where the parts are joined.
            switch self {
            case .h264: return ["-c:v","libx264","-preset","veryfast","-bf","0"]+limits
            case .h265: return ["-c:v","libx265","-preset","veryfast","-bf","0","-x265-params","log-level=error"]+limits
            }
        }
        // Keep the Apple-compatible HEVC tag when remuxing multiple segments.
        var tag:[String] { self == .h265 ? ["-tag:v","hvc1"] : [] }
    }

    struct Failure:LocalizedError {
        let message:String
        var errorDescription:String? {message}
    }
    static func output(_ executable:String,_ arguments:[String])->String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else {return ""}
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding:data,as:UTF8.self)
    }
    /// Space on the destination disk, nil when the system does not tell.
    static func available(_ folder:URL)->Int64? {
        let info = try? folder.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        let values = [info?.volumeAvailableCapacityForImportantUsage ?? 0,Int64(info?.volumeAvailableCapacity ?? 0)]
        return values.max().flatMap{$0 > 0 ? $0:nil}
    }

    /// Encodes the timeline in pieces, adds one continuous audio track and checks the result.
    /// When interrupted, the finished pieces stay beside the destination and are used again.
    @discardableResult
    static func write(_ job:Job,progress:@escaping @Sendable (Double,String)->Void) async throws -> Report {
        do {return try await encode(job,progress:progress)}
        catch {
            Pending.tidy(job)
            throw error
        }
    }
    private static func encode(_ job:Job,progress:@escaping @Sendable (Double,String)->Void) async throws -> Report {
        let cut = job.cut, s = job.settings, codec = job.codec, width = job.width, destination = job.destination
        guard let rate = cut.rate, cut.frames > 0 else {throw Failure(message:"Frequenza video non disponibile.")}
        let fm = FileManager.default
        guard let executable = ["/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg","/opt/local/bin/ffmpeg"].first(where:fm.isExecutableFile(atPath:)) else {
            throw Failure(message:"Serve FFmpeg. Installa FFmpeg con Homebrew e riprova.")
        }
        let fast = output(executable,["-hide_banner","-encoders"]).contains(" "+codec.hardware+" ")
        let version = output(executable,["-version"]).split(separator:"\n").first.map(String.init) ?? ""
        let target = destination.resolvingSymlinksInPath().standardizedFileURL
        let sources = Set(cut.segments.flatMap{[$0.movie.url]+$0.shots.map(\.photo.url)})
        guard !sources.contains(where:{$0.resolvingSymlinksInPath().standardizedFileURL == target}) else {
            throw Failure(message:"Scegli un nome diverso dal filmato sorgente.")
        }
        if let lost = sources.first(where:{!fm.isReadableFile(atPath:$0.path)}) {
            throw Failure(message:"Non trovo più "+lost.lastPathComponent+". Ricollega il disco o rimetti il file al suo posto, poi riprendi.")
        }

        // Names depend on everything that changes the image, so a valid piece is never encoded twice.
        let height = width*9/16
        var tints = [URL:Tint]()
        for seg in cut.segments where tints[seg.movie.url] == nil {tints[seg.movie.url] = try await Tint.read(seg.movie.url)}
        let tint = tints[cut.segments[0].movie.url]!
        let encoder = codec.encoder(width:width,fps:rate.value,fast:fast)+codec.tag
            + ["-pix_fmt","yuv420p","-video_track_timescale",String(rate.seekScale)]
        let list = pieces(cut)
        let common = ["1",version,rate.ratio,"\(width)",tint.tags]+encoder
        let names = list.map { piece->String in
            var key = common+["\(piece.count)"]
            if let shot = piece.shot {
                key += [stamp(shot.photo.url),shot.photo.info,s.style.border.rawValue,s.style.caption.rawValue]
                if s.entrance.animates(Double(piece.count)/rate.value) {key += [s.entrance.rawValue,stamp(piece.movie.url),"\(piece.start)"]}
            } else {key += [stamp(piece.movie.url),"\(piece.start)"]}
            return digest(key)+".mov"
        }

        let dir = job.folder
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let wanted = Set(names)
        for file in try fm.contentsOfDirectory(atPath:dir.path) where !wanted.contains(file) {
            try fm.removeItem(at:dir.appendingPathComponent(file))
        }
        try JSONEncoder().encode(job).write(to:dir.appendingPathComponent(Pending.plan),options:.atomic)

        var signature:Data?
        var ready = Set<String>()
        for (piece,name) in zip(list,names) where !ready.contains(name) {
            let file = dir.appendingPathComponent(name)
            guard fm.fileExists(atPath:file.path) else {continue}
            if let found = await Self.signature(file,piece.count,rate), signature == nil || signature == found {
                signature = found
                ready.insert(name)
            } else {try fm.removeItem(at:file)}
        }
        let missing = zip(list,names).filter{!ready.contains($0.1)}.reduce(0){$0+$1.0.count}
        let second = codec.megabits(width:width,fps:rate.value)*125000
        let need = Int64((Double(missing+cut.frames)*second*1.1+Double(cut.frames)*192000)/rate.value)
        if let free = available(destination.deletingLastPathComponent()), free < need {
            func text(_ n:Int64)->String {ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}
            throw Failure(message:"Spazio insufficiente. Durante l’esportazione servono circa \(text(need)), liberi ce ne sono \(text(free)). Scegli un altro disco, il Full HD oppure un montaggio più breve.")
        }

        let tool = Tool(executable:executable,folder:dir)
        let total = Double(cut.frames)
        var done = 0
        func report(_ frames:Int) {progress(0.94*Double(done+frames)/total,"Esportazione MP4")}
        for (piece,name) in zip(list,names) {
            try Task.checkCancellation()
            defer {done += piece.count;report(0)}
            if ready.contains(name) {continue}
            let part = "parziale-\(UUID().uuidString).mov"
            let end = ["-frames:v","\(piece.count)","-an"]+encoder+[part]
            let paint = "scale=out_color_matrix=\(tint.matrix):out_range=tv,format=yuv420p,setsar=1,"+tint.tags
            if let shot = piece.shot {
                if s.entrance.animates(Double(piece.count)/rate.value) {
                    let feed = try tool.start(["-f","rawvideo","-pix_fmt","bgra","-s","\(width)x\(height)","-framerate",rate.ratio,"-i","-","-vf",paint]+end)
                    do {
                        try await FlashRenderer.frames(shot,piece.movie,s,width:width) { i,image in
                            try feed.write(image)
                            if i%5 == 0 {report(i)}
                        }
                    } catch {
                        feed.stop()
                        if error is CancellationError {throw error}
                        throw feed.failure ?? error
                    }
                    try await feed.finish(piece.count)
                } else {
                    let still = dir.appendingPathComponent("foto.png")
                    try autoreleasepool {
                        let rep = try Export.render(shot.photo,s.style,width:width)
                        guard let png = rep.representation(using:.png,properties:[:]) else {throw CocoaError(.fileWriteUnknown)}
                        try png.write(to:still)
                    }
                    try await tool.start(["-framerate",rate.ratio,"-i",still.path,"-vf",paint+",loop=loop=-1:size=1:start=0"]+end).finish(piece.count) {report($0)}
                }
            } else {
                let own = tints[piece.movie.url]!
                // Less than half a frame of margin keeps rounding from losing the first one.
                let seek = max(0,Double(piece.start)-0.4)/rate.value
                let filter = "fps=\(rate.ratio),scale=\(width):\(height):force_original_aspect_ratio=decrease:force_divisible_by=2:in_color_matrix=\(own.matrix):out_color_matrix=\(tint.matrix):out_range=tv,"
                    + "pad=\(width):\(height):(ow-iw)/2:(oh-ih)/2,setsar=1,format=yuv420p,\(tint.tags),tpad=stop_mode=clone:stop_duration=1"
                try await tool.start((fast ? ["-hwaccel","videotoolbox"]:[])+["-ss",String(format:"%.6f",seek),"-i",piece.movie.url.path,"-vf",filter]+end)
                    .finish(piece.count) {report($0)}
            }
            let file = dir.appendingPathComponent(part)
            guard let found = await Self.signature(file,piece.count,rate), signature == nil || signature == found else {
                throw Failure(message:"Una parte del video non è stata codificata correttamente. Riprova l’esportazione.")
            }
            signature = found
            try fm.moveItem(at:file,to:dir.appendingPathComponent(name))
            ready.insert(name)
        }

        progress(0.94,"Preparazione dell’audio")
        let track = dir.appendingPathComponent("audio.raw")
        let loud = try await sound(cut,s,rate,tool,track)
        progress(0.95,"Unione delle parti")
        try names.map{"file '\($0)'\n"}.joined().write(to:dir.appendingPathComponent("parti.txt"),atomically:true,encoding:.utf8)
        let result = dir.appendingPathComponent("montaggio.mp4")
        try await tool.start(["-f","concat","-i","parti.txt","-f","s16le","-ar","48000","-ac","2","-i",track.path,"-map","0:v","-map","1:a","-c:v","copy"]
            + codec.tag+["-c:a","aac","-b:a","192k","-movflags","+faststart",result.path]).finish(nil)
        try fm.removeItem(at:track)
        var report = try await check(result,job) {progress(0.97+0.03*$0,"Controllo del file")}
        report.loud = loud
        try Task.checkCancellation()
        if fm.fileExists(atPath:destination.path) {
            _ = try fm.replaceItemAt(destination,withItemAt:result)
        } else {try fm.moveItem(at:result,to:destination)}
        try? fm.removeItem(at:dir)
        progress(1,"Controllo del file")
        return report
    }

    /// Original audio of every segment, one after the other, with the shutter clicks on top.
    /// Lengths come from the running frame count, so rounding never accumulates.
    /// Returns how many clicks go beyond the maximum level together with the voice.
    private static func sound(_ cut:Cut,_ s:Settings,_ rate:FrameRate,_ tool:Tool,_ url:URL) async throws -> Int {
        try Data().write(to:url)
        let file = try FileHandle(forUpdating:url)
        defer {try? file.close()}
        var click = [Int16]()
        if s.shutter != .off && cut.count > 0 {
            let wave = tool.folder.appendingPathComponent("clic.wav"), raw = tool.folder.appendingPathComponent("clic.raw")
            _ = try s.shutter.write(wave)
            try await tool.start(["-i",wave.path,"-f","s16le","-ar","48000","-ac","2",raw.path]).finish(nil)
            click = try Data(contentsOf:raw).withUnsafeBytes{Array($0.bindMemory(to:Int16.self))}
        }
        var frames = 0, loud = 0
        for seg in cut.segments where seg.end > seg.start {
            let from = rate.samples(frames,48000), to = rate.samples(frames+seg.end-seg.start,48000)
            let raw = tool.folder.appendingPathComponent("tratto.raw")
            if seg.movie.audio {
                try await tool.start(["-ss",String(Double(seg.start)/rate.value),"-vn","-i",seg.movie.url.path,"-map","0:a:0","-af",
                    "aresample=48000:async=1:first_pts=0,aformat=sample_fmts=s16:channel_layouts=stereo,apad,atrim=end_sample=\(to-from)",
                    "-f","s16le",raw.path]).finish(nil)
                let part = try FileHandle(forReadingFrom:raw)
                defer {try? part.close()}
                try file.seek(toOffset:UInt64(from*4))
                while let data = try part.read(upToCount:1<<22), !data.isEmpty {
                    try Task.checkCancellation()
                    try file.write(contentsOf:data)
                }
                try FileManager.default.removeItem(at:raw)
            }
            // Fills a missing or short track with silence.
            try file.truncate(atOffset:UInt64(to*4))
            for shot in seg.shots where !click.isEmpty {
                let at = rate.samples(frames+shot.frame-seg.start,48000)
                let room = min(rate.samples(frames+min(shot.end,seg.end)-seg.start,48000)-at,click.count/2)
                guard room > 0 else {continue}
                try file.seek(toOffset:UInt64(at*4))
                guard let data = try file.read(upToCount:room*4) else {continue}
                var values = data.withUnsafeBytes{Array($0.bindMemory(to:Int16.self))}
                var over = 0
                for i in values.indices {
                    let sum = Int(values[i])+Int(click[i])
                    if abs(sum) > 36000 {over += 1}
                    values[i] = Int16(clamping:sum)
                }
                // About half a millisecond on both channels: shorter peaks are not audible.
                if over > 48 {loud += 1}
                try file.seek(toOffset:UInt64(at*4))
                try file.write(contentsOf:values.withUnsafeBytes{Data($0)})
            }
            frames += seg.end-seg.start
        }
        return loud
    }
}

/// One FFmpeg run at a time, with progress, readable errors and cancellation.
struct Tool {
    let executable:String
    let folder:URL

    func start(_ args:[String]) throws -> Run {try Run(self,args)}

    final class Run {
        private let process = Process()
        private let log:URL, stat:URL
        private let input = Pipe()

        init(_ tool:Tool,_ args:[String]) throws {
            log = tool.folder.appendingPathComponent("log")
            stat = tool.folder.appendingPathComponent("progress")
            try Data().write(to:log)
            try Data().write(to:stat)
            let errors = try FileHandle(forWritingTo:log)
            defer {try? errors.close()}
            process.executableURL = URL(fileURLWithPath:tool.executable)
            process.currentDirectoryURL = tool.folder
            process.arguments = ["-v","error","-y","-progress",stat.path]+args
            process.standardError = errors
            process.standardInput = args.contains("-") ? input:FileHandle.nullDevice
            // A broken pipe must become an error, not close the app.
            _ = fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
            try process.run()
        }
        deinit {if process.isRunning {process.terminate()}}
        private var frames:Int? {
            (try? String(contentsOf:stat,encoding:.utf8))?.split(separator:"\n").last{$0.hasPrefix("frame=")}
                .flatMap{Int($0.dropFirst(6).trimmingCharacters(in:.whitespaces))}
        }
        var failure:MP4.Failure? {
            let reason = (try? String(contentsOf:log,encoding:.utf8)) ?? ""
            return reason.isEmpty ? nil:MP4.Failure(message:"Esportazione MP4 non riuscita. "+String(reason.suffix(600)))
        }
        func write(_ image:CVPixelBuffer) throws {
            CVPixelBufferLockBaseAddress(image,.readOnly)
            defer {CVPixelBufferUnlockBaseAddress(image,.readOnly)}
            guard let base = CVPixelBufferGetBaseAddress(image) else {throw CocoaError(.featureUnsupported)}
            let stride = CVPixelBufferGetBytesPerRow(image), row = CVPixelBufferGetWidth(image)*4, rows = CVPixelBufferGetHeight(image)
            let handle = input.fileHandleForWriting
            if stride == row {
                try handle.write(contentsOf:Data(bytesNoCopy:base,count:row*rows,deallocator:.none))
            } else {
                for y in 0..<rows {try handle.write(contentsOf:Data(bytesNoCopy:base+y*stride,count:row,deallocator:.none))}
            }
        }
        func stop() {
            if process.isRunning {process.terminate()}
            process.waitUntilExit()
        }
        /// Waits for the end. With `count` the number of written frames must match.
        func finish(_ count:Int?,_ progress:(Int)->Void = {_ in}) async throws {
            try? input.fileHandleForWriting.close()
            while process.isRunning {
                if Task.isCancelled {stop();throw CancellationError()}
                if let count, let frames {progress(min(frames,count))}
                try? await Task.sleep(nanoseconds:50_000_000)
            }
            guard process.terminationStatus == 0 else {throw failure ?? MP4.Failure(message:"Esportazione MP4 non riuscita.")}
            if let count, frames != count {
                throw MP4.Failure(message:"Una parte del video è incompleta: \(frames ?? 0) fotogrammi su \(count).")
            }
        }
    }
}
