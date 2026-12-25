import AppKit

enum MP4 {
    enum Codec:String,CaseIterable {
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
            switch self {
            case .h264: return ["-c:v","libx264","-preset","veryfast"]+limits
            case .h265: return ["-c:v","libx265","-preset","veryfast","-x265-params","log-level=error"]+limits
            }
        }
        // Keep the Apple-compatible HEVC tag when remuxing multiple segments.
        var tag:[String] { self == .h265 ? ["-tag:v","hvc1"] : [] }
    }

    struct Failure:LocalizedError {
        let message:String
        var errorDescription:String? {message}
    }
    static func encoders(_ executable:String)->String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:executable)
        process.arguments = ["-hide_banner","-encoders"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else {return ""}
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding:data,as:UTF8.self)
    }
    static func write(_ cut:Cut,_ s:Settings,_ destination:URL,width:Int,codec:Codec,progress:@escaping @Sendable (Double)->Void) async throws {
        guard let rate = cut.rate, cut.frames > 0 else {throw Failure(message:"Frequenza video non disponibile.")}
        let fm = FileManager.default
        guard let executable = ["/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg","/opt/local/bin/ffmpeg"].first(where:fm.isExecutableFile(atPath:)) else {
            throw Failure(message:"Serve FFmpeg. Installa FFmpeg con Homebrew e riprova.")
        }
        let fast = encoders(executable).contains(" "+codec.hardware+" ")
        let target = destination.resolvingSymlinksInPath().standardizedFileURL
        guard !cut.segments.contains(where:{$0.movie.url.resolvingSymlinksInPath().standardizedFileURL == target}) else {
            throw Failure(message:"Scegli un nome diverso dal filmato sorgente.")
        }
        let dir = destination.deletingLastPathComponent().appendingPathComponent(".StreetCut-"+UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:dir)}
        let result = dir.appendingPathComponent("montaggio.mp4")
        let log = dir.appendingPathComponent("log")
        let stat = dir.appendingPathComponent("progress")
        let fps = rate.ratio, height = width*9/16
        func seconds(_ frames:Int)->String {String(Double(frames)/rate.value)}
        func run(_ args:[String],start:Int,count:Int) async throws {
            try Task.checkCancellation()
            try Data().write(to:log)
            try Data().write(to:stat)
            let errors = try FileHandle(forWritingTo:log)
            defer {try? errors.close()}
            let process = Process()
            process.executableURL = URL(fileURLWithPath:executable)
            process.currentDirectoryURL = dir
            process.arguments = ["-nostdin","-v","error","-y","-progress",stat.path]+args
            process.standardError = errors
            try process.run()
            while process.isRunning {
                if Task.isCancelled {
                    process.terminate()
                    process.waitUntilExit()
                    throw CancellationError()
                }
                if let line = (try? String(contentsOf:stat,encoding:.utf8))?.split(separator:"\n").last(where:{$0.hasPrefix("frame=")}),
                   let frame = Int(line.dropFirst(6)) {
                    progress(min(0.99,Double(start+min(frame,count))/Double(cut.frames)))
                }
                try? await Task.sleep(nanoseconds:250_000_000)
            }
            guard process.terminationStatus == 0 else {
                let reason = (try? String(contentsOf:log,encoding:.utf8)) ?? ""
                throw Failure(message:"Esportazione MP4 non riuscita. "+String(reason.suffix(600)))
            }
        }
        let click = dir.appendingPathComponent("clic.wav")
        if s.shutter != .off {_ = try s.shutter.write(click)}
        let multi = cut.segments.count > 1
        let audio = ["-c:a","aac","-b:a","192k","-movflags","+faststart"]
        var done = 0, list = ""
        for (index,seg) in cut.segments.enumerated() {
            let count = seg.end-seg.start
            guard count > 0 else {continue}
            let duration = seconds(count)
            var args = (fast ? ["-hwaccel","videotoolbox"] : [])+["-ss",seconds(seg.start),"-i",seg.movie.url.path]
            var filters = ["[0:v:0]fps=\(fps),scale=\(width):\(height):force_original_aspect_ratio=decrease:force_divisible_by=2:out_range=tv,pad=\(width):\(height):(ow-iw)/2:(oh-ih)/2,setsar=1,format=yuv420p,tpad=stop_mode=clone:stop_duration=1,trim=end_frame=\(count)[v0]"]
            let source = seg.movie.audio ? "[0:a:0]aresample=48000:async=1:first_pts=0,apad" : "anullsrc=r=48000:cl=stereo"
            filters.append(source+",aformat=channel_layouts=stereo,atrim=duration="+duration+"[a0]")
            let n = seg.shots.count
            let sound = s.shutter != .off && n > 0
            if sound {
                args += ["-i",click.path]
                filters.append("[1:a]aresample=48000,asplit=\(n)"+(0..<n).map{"[c\($0)]"}.joined())
            }
            for (i,shot) in seg.shots.enumerated() {
                try Task.checkCancellation()
                let path = dir.appendingPathComponent("foto-\(i).png")
                try autoreleasepool {
                    let rep = try Export.render(shot.photo,s.style,width:width)
                    guard let png = rep.representation(using:.png,properties:[:]) else {throw CocoaError(.fileWriteUnknown)}
                    try png.write(to:path)
                }
                args += ["-i",path.path]
                let first = shot.frame-seg.start, last = shot.end-seg.start
                let input = i+(sound ? 2 : 1)
                filters.append("[\(input):v]format=yuv420p[p\(i)]")
                filters.append("[v\(i)][p\(i)]overlay=enable='between(t*\(fps),\(first)-0.5,\(last)-0.5)'[v\(i+1)]")
                if sound {
                    filters.append("[c\(i)]atrim=duration=\(seconds(last-first)),adelay=\(rate.samples(first,48000))S:all=1[d\(i)]")
                }
            }
            if sound {
                filters.append("[a0]"+(0..<n).map{"[d\($0)]"}.joined()+"amix=inputs=\(n+1):duration=first:normalize=0[a]")
            }
            let part = "parte-\(index).mov"
            args += ["-filter_complex",filters.joined(separator:";"),"-map","[v\(n)]","-map",sound ? "[a]" : "[a0]","-t",duration]
            args += codec.encoder(width:width,fps:rate.value,fast:fast) + codec.tag
            args += ["-pix_fmt","yuv420p","-ar","48000","-ac","2"]
            args += multi ? ["-c:a","pcm_s16le",part] : audio+[result.path]
            try await run(args,start:done,count:count)
            done += count
            list += "file '\(part)'\n"
        }
        if multi {
            try list.write(to:dir.appendingPathComponent("parti.txt"),atomically:true,encoding:.utf8)
            try await run(["-f","concat","-i","parti.txt","-c:v","copy"]+codec.tag+audio+[result.path],start:done,count:0)
        }
        try Task.checkCancellation()
        if fm.fileExists(atPath:destination.path) {
            _ = try fm.replaceItemAt(destination,withItemAt:result)
        } else {try fm.moveItem(at:result,to:destination)}
        progress(1)
    }
}
