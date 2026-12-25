import Foundation
import AppKit
import AVFoundation
@main struct Smoke {
    static func main() async throws {
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let (movies,photos,errors) = try await Read.scan(root.appendingPathComponent("Esempio/Video"),root.appendingPathComponent("Esempio/Foto"))
        precondition(errors.isEmpty && movies.count == 1 && photos.count == 2 && movies[0].audio)
        let p = photos.sorted{$0.name<$1.name}
        precondition(p.allSatisfy{$0.source == "EXIF" && !$0.info.isEmpty} && movies[0].source == "QuickTime")
        precondition(movies[0].rate == FrameRate(25))
        for n in [24000,30000,60000,120000] {
            let rate = FrameRate(n,1001)
            precondition(FrameRate.detect(Float(rate.value),nil) == rate)
            precondition(rate.frame(at:Double(n)/rate.value) == n)
            precondition(rate.samples(n,48000) == 1001*48000)
        }
        precondition(p.allSatisfy{!$0.camera.isEmpty || !$0.precise})
        precondition(Cut(movies,p,Settings()).segments[0].shots.map(\.frame) == [75,250])
        spacing()
        looks()
        try await clocks(movies[0],URL(fileURLWithPath:CommandLine.arguments[1]))
        var s = Settings()
        s.delay = 0.2
        let cut = Cut(movies,p,s)
        precondition(cut.count == 2 && cut.segments.count == 1 && cut.frames == 350)
        precondition(cut.segments[0].shots.map(\.frame) == [80,255])
        var hour = movies[0]
        hour.duration = 3600
        precondition(!s.trim && Cut([hour],p,s).frames == 3600*25)
        let estimate = MP4.Estimate(cut)
        let hevc = estimate.bytes(width:3840,codec:.h265)
        precondition(hevc > 0 && hevc < estimate.bytes(width:3840,codec:.h264))
        precondition(hevc > estimate.bytes(width:1920,codec:.h265))
        precondition(MP4.Estimate(Cut([hour],p,s)).bytes(width:3840,codec:.h265) > hevc)
        // Simulate successive text edits without a submit or focus change.
        var live = Settings()
        live.delay = 0.2
        live.trim = true
        var edits = TimingEdits()
        edits.edit(.before,"1",settings:&live)
        edits.edit(.after,"1,5",settings:&live)
        let first = Cut(movies,[p[1]],live)
        precondition(first.segments[0].start == 230 && first.segments[0].end == 293)
        edits.edit(.before,"10",settings:&live)
        let changed = Cut(movies,[p[1]],live)
        precondition(changed.segments[0].start == 5)
        precondition(MP4.Estimate(changed).bytes(width:3840,codec:.h265) > MP4.Estimate(first).bytes(width:3840,codec:.h265))
        edits.edit(.shift,"-0.2",settings:&live)
        precondition(Cut(movies,[p[1]],live).segments[0].start == 0)
        for raw in ["","-","NaN","1,5.2","86401","0"] {
            edits.edit(.after,raw,settings:&live)
            precondition(edits.invalidField(in:live) == .after)
        }
        live.trim = false
        precondition(edits.invalidField(in:live) == nil)
        edits.edit(.shift,"-",settings:&live)
        precondition(edits.invalidField(in:live) == .shift)
        // The scene of each shot stays visible for a second before its photo.
        func series(_ gaps:[Double])->Cut {
            var at = 1.0
            let list = ([0]+gaps).enumerated().map { i,gap in
                at += gap
                return Media(url:URL(fileURLWithPath:"/s\(i).jpg"),date:movies[0].date.addingTimeInterval(at),source:"EXIF")
            }
            return Cut(movies,list,Settings())
        }
        func breaks(_ cut:Cut)->[Int] {
            let list = cut.segments[0].shots
            return zip(list,list.dropFirst()).map{$1.frame-$0.end}
        }
        precondition(breaks(series([4,3.2,2.6])) == [25,25,25] && series([4,3.2,2.6]).crowded.isEmpty)
        precondition(breaks(series([5])) == [50])
        precondition(breaks(series([2])) == [12] && series([2]).crowded.map(\.name) == ["s1.jpg"])
        precondition(breaks(series([0.4])) == [0] && series([0.4]).count == 2)
        s.trim = true
        let merged = Cut(movies,p,s)
        precondition(merged.segments.count == 1 && merged.frames == 350)
        s.before = 1
        s.after = 1.5
        let brief = Cut(movies,p,s)
        precondition(MP4.Estimate(brief).bytes(width:3840,codec:.h265) < hevc)
        precondition(brief.segments.map(\.start) == [55,230])
        precondition(brief.segments.map(\.end) == [118,293])
        precondition(brief.segments[0].shots.first?.end == 118)
        s.after = 3
        let split = Cut(movies,p,s)
        precondition(split.segments.count == 2 && split.segments.last?.start == 230)
        s.shift = 100
        precondition(Cut(movies,p,s).missing.count == 2)
        s.shift = 0
        precondition(Cut(movies,[p[0],p[0]],s).missing.count == 1)
        let dest = try await Export.write(split,s,URL(fileURLWithPath:CommandLine.arguments[1]))
        let xml = try String(contentsOf:dest.appendingPathComponent("Info.fcpxml"),encoding:.utf8)
        precondition(xml.components(separatedBy:"ref=\"shutter\"").count == 3)
        let document = try XMLDocument(xmlString:xml)
        let images = try document.nodes(forXPath:"/fcpxml/resources/asset[@format='r2']")
        precondition(images.count == 2 && images.allSatisfy { ($0 as? XMLElement)?.attribute(forName:"duration") == nil })
        let titles = try document.nodes(forXPath:"/fcpxml/event/project/sequence/spine/asset-clip")
        precondition(titles.count == 2)
        for (node,segment) in zip(titles,split.segments) {
            let video = try node.nodes(forXPath:"video[@lane='1']/@offset").map(\.stringValue)
            let audio = try node.nodes(forXPath:"audio[@lane='-1'][@ref='shutter']/@offset").map(\.stringValue)
            precondition(video == audio && video == segment.shots.map{split.rate!.time($0.frame)})
        }
        for border in Border.allCases {
            for caption in Caption.allCases {
                try autoreleasepool {
                    let rep = try Export.render(p[0],PrintStyle(border:border,caption:caption),width:640)
                    precondition(rep.pixelsHigh == 360 && rep.cgImage != nil)
                }
            }
        }
        let folder = URL(fileURLWithPath:CommandLine.arguments[1])
        var samples = Set<Data>()
        for sound in Shutter.allCases where sound != .off {
            let url = folder.appendingPathComponent(sound.rawValue+".wav")
            let info = try sound.write(url)
            let file = try AVAudioFile(forReading:url)
            precondition(file.length == info.frames && info.frames > 0)
            samples.insert(try Data(contentsOf:url))
        }
        precondition(samples.count == 3)
        s.shutter = .off
        let silent = try await Export.write(split,s,folder)
        let silentXML = try String(contentsOf:silent.appendingPathComponent("Info.fcpxml"),encoding:.utf8)
        precondition(!silentXML.contains("shutter"))
        if ProcessInfo.processInfo.environment["STREETCUT_TEST_MP4"] == "1" {
            var short = s
            short.before = 0.2
            short.delay = 0
            short.hold = 0.5
            short.after = 0.5
            short.shutter = .classic
            for codec in MP4.Codec.allCases {
                for width in [1920,3840] {
                    let plan = width == 1920 ? split : Cut(movies,[p[0]],short)
                    let config = width == 1920 ? s : short
                    let video = folder.appendingPathComponent("Test-\(codec.rawValue)-\(width).mp4")
                    let report = try await MP4.write(MP4.Job(cut:plan,settings:config,destination:video,width:width,codec:codec)) {_,_ in}
                    precondition(report.good && report.photos == plan.count && report.frames == plan.frames)
                    let asset = AVURLAsset(url:video)
                    let duration = try await asset.load(.duration).seconds
                    let audioTracks = try await asset.loadTracks(withMediaType:.audio)
                    let videoTracks = try await asset.loadTracks(withMediaType:.video)
                    precondition(abs(duration-Double(plan.frames)/plan.rate!.value) < 0.04)
                    precondition(audioTracks.count == 1 && videoTracks.count == 1)
                    let size = try await videoTracks[0].load(.naturalSize)
                    let formats = try await videoTracks[0].load(.formatDescriptions)
                    precondition(size.width == CGFloat(width))
                    // Every frame survives the encoding and the join of the segments.
                    let reader = try AVAssetReader(asset:asset)
                    let output = AVAssetReaderTrackOutput(track:videoTracks[0],outputSettings:nil)
                    reader.add(output)
                    precondition(reader.startReading())
                    var frames = 0
                    while let sample = output.copyNextSampleBuffer() {frames += CMSampleBufferGetNumSamples(sample)}
                    precondition(frames == plan.frames)
                    let written = try FileManager.default.attributesOfItem(atPath:video.path)[.size] as! Int
                    precondition(Double(written) < 1.5*Double(MP4.Estimate(plan).bytes(width:width,codec:codec)))
                    precondition(CMFormatDescriptionGetMediaSubType(formats[0]) == (codec == .h265 ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264))
                }
            }
        }
        if ProcessInfo.processInfo.environment["STREETCUT_TEST_MP4"] == "1" {try await colours(movies[0],folder);try await exports(p,folder)}
        print(dest.path)
    }

    // The effect starts from the footage, settles inside the frame and leaves nothing behind.
    static func looks() {
        precondition(Entrance.cut.look(0,3) == Entrance.Look() && Entrance.flash.look(0,0.5) == Entrance.Look())
        for duration in [0.6,1,1.5,3,20] {
            let e = Entrance.flash
            precondition(e.look(0,duration).veil == 0 && e.look(0,duration).flash == 0.75)
            let last = e.look(duration-0.04,duration)
            precondition(last.opacity < 0.02 && last.veil < 0.02 && last.flash == 0)
            for i in 0...Int(duration*50) {
                let x = e.look(Double(i)/50,duration)
                precondition((0...1).contains(x.opacity) && (0...1).contains(x.veil) && x.scale <= 1.0001 && x.scale > 0.85)
            }
        }
    }

    // The Palermo movie has no colour description: the photo must keep its colours anyway.
    static func colours(_ movie:Media,_ folder:URL) async throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:960,pixelsHigh:540,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let wanted = [200,50,20]
        for y in 0..<540 {for x in 0..<960 {for c in 0..<3 {rep.bitmapData![y*rep.bytesPerRow+x*rep.bitsPerPixel/8+c] = UInt8(wanted[c])}}}
        let url = folder.appendingPathComponent("rosso.png")
        try rep.representation(using:.png,properties:[:])!.write(to:url)
        let photo = Media(url:url,date:movie.date.addingTimeInterval(2),source:"EXIF")
        var s = Settings()
        s.style = PrintStyle(border:.none,caption:.off)
        for entrance in Entrance.allCases {
            s.entrance = entrance
            let cut = Cut([movie],[photo],s), video = folder.appendingPathComponent("colore-\(entrance.rawValue).mp4")
            let report = try await MP4.write(MP4.Job(cut:cut,settings:s,destination:video,width:1920,codec:.h265)) {_,_ in}
            precondition(report.good,report.note)
            let buffer = try await Footage(video,cut.rate!,first:80,count:1).frame()
            CVPixelBufferLockBaseAddress(buffer,.readOnly)
            defer {CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
            let pixel = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to:UInt8.self)+540*CVPixelBufferGetBytesPerRow(buffer)+960*4
            for c in 0..<3 {precondition(abs(Int(pixel[2-c])-wanted[c]) <= 4,"\(entrance) \(c) \(pixel[2-c])")}
        }
    }

    // The movie carries its frame number in the pixels, so a shifted frame cannot hide.
    static func exports(_ stills:[Media],_ folder:URL) async throws {
        let origin = Date(timeIntervalSince1970:1_800_000_000), fm = FileManager.default
        for (rate,codec) in [(FrameRate(25),MP4.Codec.h265),(FrameRate(30000,1001),.h264)] {
            let length = 400
            var movies = [Media]()
            for k in 0..<2 {
                let url = folder.appendingPathComponent("numeri-\(rate.numerator)-\(k).mp4")
                try await numbers(url,rate,k*length..<(k+1)*length)
                movies.append(Media(url:url,date:origin.addingTimeInterval(Double(k*length)/rate.value),source:k == 0 ? "QuickTime":Media.continuation,
                                    duration:Double(length)/rate.value,rate:rate,take:"n"))
            }
            // Reading can start anywhere without slipping by one frame.
            for first in [0,1,37,157,250,399] {
                let count = min(3,length-first), footage = try await Footage(movies[1].url,rate,first:first,count:count)
                for i in 0..<count {
                    let shown = number(try footage.frame())
                    precondition(shown == length+first+i,"frame \(length+first+i) shows \(shown)")
                }
            }
            // The last photo gets its own copy, to change it later.
            let copy = folder.appendingPathComponent("copia-\(rate.numerator).jpg")
            try fm.copyItem(at:stills[0].url.resolvingSymlinksInPath(),to:copy)
            let photos = [(stills[0].url,40),(stills[1].url,150),(stills[0].url,170),(copy,500)].enumerated().map { i,item in
                Media(url:i == 2 ? stills[1].url:item.0,date:origin.addingTimeInterval(Double(item.1)/rate.value),source:"EXIF",info:"35 mm")
            }
            for entrance in Entrance.allCases {
                var s = Settings()
                s.entrance = entrance
                s.hold = 2
                let cut = Cut(movies,photos,s)
                precondition(cut.count == 4 && cut.frames == 2*length)
                let list = MP4.pieces(cut)
                precondition(list.reduce(0){$0+$1.count} == cut.frames && list.filter{$0.shot != nil}.count == 4)
                let url = folder.appendingPathComponent("numerato-\(entrance.rawValue)-\(rate.numerator).mp4")
                let job = MP4.Job(cut:cut,settings:s,destination:url,width:1920,codec:codec)
                // Interrupted after some parts: they stay, and are not encoded again.
                let task = Task {try await MP4.write(job) {value,_ in if value > 0.45 {withUnsafeCurrentTask{$0?.cancel()}}}}
                do {_ = try await task.value;preconditionFailure("not cancelled")} catch is CancellationError {}
                precondition(!fm.fileExists(atPath:url.path))
                @Sendable func parts() throws -> [String:Date] {
                    var found = [String:Date]()
                    for name in try FileManager.default.contentsOfDirectory(atPath:job.folder.path) where name.hasSuffix(".mov") && !name.hasPrefix("parziale") {
                        found[name] = try FileManager.default.attributesOfItem(atPath:job.folder.appendingPathComponent(name).path)[.modificationDate] as? Date
                    }
                    return found
                }
                let kept = try parts()
                precondition(!kept.isEmpty && kept.count < list.count)
                // The saved plan is enough to continue, as after closing the app.
                let saved = try JSONDecoder().decode(MP4.Job.self,from:Data(contentsOf:job.folder.appendingPathComponent(MP4.Pending.plan)))
                precondition(saved.folder == job.folder)
                // Stopped during the checks: the heavy temporary files must not stay.
                let last = Task {try await MP4.write(saved) {_,stage in if stage == "Controllo del file" {withUnsafeCurrentTask{$0?.cancel()}}}}
                do {_ = try await last.value;preconditionFailure("not cancelled")} catch is CancellationError {}
                let left = try fm.contentsOfDirectory(atPath:job.folder.path).filter{!$0.hasSuffix(".mov")}
                precondition(left == [MP4.Pending.plan],"\(left)")
                // Developing one photo again redoes only its own part.
                let all = Task {try await MP4.write(saved) {_,stage in if stage == "Preparazione dell’audio" {withUnsafeCurrentTask{$0?.cancel()}}}}
                do {_ = try await all.value;preconditionFailure("not cancelled")} catch is CancellationError {}
                let complete = try parts()
                precondition(complete.count == list.count && kept.allSatisfy{complete[$0.key] == $0.value})
                try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:entrance == .cut ? 1:2)],ofItemAtPath:copy.path)
                let watcher = Watch()
                let report = try await MP4.write(saved) {_,stage in
                    if stage == "Unione delle parti", watcher.parts.isEmpty {watcher.parts = (try? parts()) ?? [:]}
                }
                precondition(watcher.parts.count == list.count && complete.filter{watcher.parts[$0.key] != $0.value}.count == 1)
                precondition(report.good && report.frames == 2*length && report.clicks == 4 && report.unheard == 0,report.note)
                precondition(!fm.fileExists(atPath:job.folder.path))
                try await verify(url,cut,rate)
                // The checks notice a photo and a click in the wrong place.
                var moved = saved.cut
                let wrong = moved.segments[1].shots[0]
                moved.segments[1].shots[0] = Shot(photo:wrong.photo,frame:wrong.frame+60,end:wrong.end+60)
                let refused = try await MP4.check(url,MP4.Job(cut:moved,settings:s,destination:url,width:1920,codec:codec)) {_ in}
                precondition(refused.wrong == [wrong.photo.name])
                moved.segments[1].shots[0] = Shot(photo:wrong.photo,frame:wrong.frame+3,end:wrong.end+3)
                let late = try await MP4.check(url,MP4.Job(cut:moved,settings:s,destination:url,width:1920,codec:codec)) {_ in}
                precondition(late.late == [wrong.photo.name])
                if entrance == .flash && rate == FrameRate(25) {
                    let project = try await Export.write(cut,s,folder)
                    let xml = try XMLDocument(contentsOf:project.appendingPathComponent("Info.fcpxml"))
                    let clips = try xml.nodes(forXPath:"//asset-clip[@lane='1']"), images = try xml.nodes(forXPath:"//video")
                    precondition(clips.count == 4 && images.isEmpty)
                    let clip = AVURLAsset(url:project.deletingLastPathComponent().appendingPathComponent("Fotografie/SC-0001.mov"))
                    let shown = cut.segments[0].shots[0]
                    let duration = try await clip.load(.duration)
                    precondition(abs(duration.seconds*rate.value-Double(shown.end-shown.frame)) < 0.01)
                }
            }
        }
    }
    final class Watch:@unchecked Sendable {var parts = [String:Date]()}
    static let bits = 12
    /// Twelve black or white squares in the lower part of the frame.
    static func numbers(_ url:URL,_ rate:FrameRate,_ range:Range<Int>) async throws {
        try await film(url,rate,range,[]) { base,stride,n in
            for b in 0..<bits {
                for y in 440..<500 {memset(base+y*stride+(60+b*70)*4,n>>b&1 == 1 ? 235:20,60*4)}
            }
        }
    }
    static func number(_ buffer:CVPixelBuffer)->Int {
        CVPixelBufferLockBaseAddress(buffer,.readOnly)
        defer {CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to:UInt8.self), stride = CVPixelBufferGetBytesPerRow(buffer)
        return (0..<bits).reduce(0){$0|(base[470*stride+(90+$1*70)*4] > 128 ? 1<<$1:0)}
    }
    static func verify(_ url:URL,_ cut:Cut,_ rate:FrameRate) async throws {
        let footage = try await Footage(url,rate,first:0,count:cut.frames,width:960)
        var at = 0
        for seg in cut.segments {
            for n in seg.start..<seg.end {
                let buffer = try footage.frame()
                defer {at += 1}
                if seg.shots.contains(where:{n >= $0.frame && n < $0.end}) {continue}
                let value = number(buffer)
                precondition(value == at,"frame \(at) shows \(value)")
            }
        }
    }

    // Durations and breaks on thousands of invented cases, without any video.
    static func spacing() {
        let origin = Date(timeIntervalSince1970:1_800_000_000)
        func clip(_ name:String,_ at:Double,_ seconds:Double,_ rate:FrameRate,_ take:String,_ next:Bool = false)->Media {
            Media(url:URL(fileURLWithPath:"/"+name),date:origin.addingTimeInterval(at),source:next ? Media.continuation:"QuickTime",duration:seconds,rate:rate,take:take)
        }
        func photos(_ times:[Double])->[Media] {
            times.enumerated().map{Media(url:URL(fileURLWithPath:"/p\($0.offset).jpg"),date:origin.addingTimeInterval($0.element),source:"EXIF")}
        }
        // A larger distance never shortens the photo, nor the footage below one second.
        for rate in [FrameRate(25,1),FrameRate(30000,1001),FrameRate(24,1),FrameRate(60000,1001)] {
            let f = rate.value, second = Int(f.rounded()), least = Int((1.5*f).rounded()), start = Int((0.6*f).rounded())+5
            var last = (photo:0,footage:0)
            for gap in 1...600 {
                let photo = Cut.room(gap,f), footage = gap-photo
                precondition(photo > 0 && footage >= 0)
                guard gap >= start else {precondition(footage == 0); continue}
                precondition(footage >= min(second,max(5,gap-least)))
                precondition(photo >= last.photo && footage >= min(last.footage,second))
                last = (photo,footage)
            }
        }
        // One take split in two files behaves like a single file.
        var seed:UInt64 = 11
        func dice(_ n:Int)->Int {seed = seed &* 6364136223846793005 &+ 1442695040888963407;return Int((seed>>33)%UInt64(n))}
        let rate = FrameRate(25,1)
        let whole = [clip("a.mp4",0,80,rate,"t")]
        let split = [clip("a.mp4",0,40,rate,"t"),clip("b.mp4",40,40,rate,"t",true)]
        for _ in 0..<3000 {
            let times = Set((0..<(1+dice(20))).map{_ in dice(2000)}).sorted().map{Double($0)/25}
            let one = Cut(whole,photos(times),Settings()), two = Cut(split,photos(times),Settings())
            precondition(one.early == two.early && one.count == times.count && two.count == times.count)
            // A photo stopped by the end of the file leaves more footage, so warnings can only decrease.
            precondition(two.crowded.allSatisfy(one.crowded.contains))
            let shots = one.segments[0].shots
            let joined = two.segments[0].shots+two.segments[1].shots.map{Shot(photo:$0.photo,frame:$0.frame+1000,end:$0.end+1000)}
            for (x,y) in zip(shots,joined) {
                precondition(x.photo == y.photo && x.frame == y.frame)
                // A photo cannot continue into the next file.
                precondition(y.end == (x.frame < 1000 ? min(x.end,1000):x.end))
            }
            for (cut,list) in [(one,shots),(two,joined)] {
                for (x,y) in zip(list,list.dropFirst()) {
                    precondition(x.end <= y.frame && cut.crowded.contains(y.photo) == (y.frame-x.end < 25))
                }
            }
        }
        // The start of a recording is reported, a continuation is not.
        precondition(Cut(whole,photos([0.4,9]),Settings()).early.map(\.name) == ["p0.jpg"])
        precondition(Cut(split,photos([40.4]),Settings()).early.isEmpty)
        let apart = [clip("a.mp4",0,40,rate,"t"),clip("c.mp4",60,40,rate,"u")]
        precondition(Cut(apart,photos([39.8,60.2]),Settings()).early.map(\.name) == ["p1.jpg"])
        precondition(Cut(apart,photos([39.8,60.2]),Settings()).crowded.isEmpty)
        // With the cuts a continuation can follow another scene.
        var trimmed = Settings()
        trimmed.trim = true
        precondition(Cut(split,photos([40.4]),trimmed).early.count == 1)
    }

    // Split recordings, measured offsets and rejection of random coincidences.
    static func clocks(_ sample:Media,_ folder:URL) async throws {
        let origin = Date(timeIntervalSince1970:1_800_000_000), rate = FrameRate(30000,1001)
        func clip(_ name:String,_ at:Double,_ frames:Int)->Media {
            Media(url:folder.appendingPathComponent(name),date:origin.addingTimeInterval(at),source:"QuickTime",
                  duration:Double(frames)/rate.value,rate:rate,take:folder.appendingPathComponent(name).path)
        }
        func photo(_ name:String,_ at:Double,_ camera:String = "X100VI")->Media {
            Media(url:URL(fileURLWithPath:"/"+name),date:origin.addingTimeInterval(at),source:"EXIF",camera:camera,precise:true)
        }
        let length = 600, seconds = Double(length)/rate.value
        // The second clip claims to start two seconds too late.
        let a = clip("VID_20270115_080000_005.mp4",0,length), b = clip("VID_20270115_080000_006.mp4",seconds+2,length)
        let joined = Read.join([b,a])
        precondition(joined.map(\.name) == [a.name,b.name] && joined[0].take == joined[1].take)
        precondition(abs(joined[1].date.timeIntervalSince(origin)-seconds) < 0.0001)
        // A missing clip, a repeated index or a distant date keep their own time.
        for other in [clip("VID_20270115_080000_007.mp4",50,length),clip("VID_20270115_080000_005.mov",21,length),clip("VID_20270115_080000_006.mp4",90,length),clip("GX010006.mp4",21,length)] {
            let kept = Read.join([a,other])
            precondition(kept[1].date == other.date && kept[0].take != kept[1].take)
        }

        // Two cameras with different clocks can swap the EXIF order.
        var two = Settings()
        two.offsets = [ClockKey(take:a.take,camera:"A"):3,ClockKey(take:a.take,camera:"B"):0]
        let swapped = Cut([joined[0]],[photo("a.jpg",5,"A"),photo("b.jpg",6,"B")],two).segments[0].shots
        precondition(swapped.map(\.photo.name) == ["b.jpg","a.jpg"] && swapped[0].end <= swapped[1].frame)
        two.align(photo("b.jpg",6,"B"),joined[0],at:7)
        precondition(two.offset(ClockKey(take:a.take,camera:"A")) == 3 && two.offset(ClockKey(take:a.take,camera:"B")) == 1)

        // Real decoding: a small screen turns black at known frames, across two files.
        let offset = -0.7
        let blacks = [90,250,420,597,760,1000]
        try await film(a.url,rate,0..<length,blacks)
        try await film(b.url,rate,length..<2*length,blacks)
        let shots = blacks.enumerated().map{photo("f\($0.offset).jpg",Double($0.element)/rate.value-offset)}
        let found = try await Sync.measure(joined,shots,Settings()) {_ in}
        precondition(found.count == 1 && found[0].confirmed == blacks.count)
        precondition(abs((found[0].offset ?? 0)-offset) < 0.02)
        let outcome = Sync.Outcome(found,photos:shots,movies:joined,settings:Settings())
        precondition(outcome.complete && outcome.settings!.offsets.isEmpty)
        let timed = Cut(joined,shots,outcome.settings!)
        precondition(timed.segments[0].shots.map(\.frame) == [90,250,420,597])
        precondition(timed.segments[1].shots.map(\.frame) == [160,400])
        // A clock ten seconds away needs the wider search.
        let far = shots.map{photo($0.name,$0.date.timeIntervalSince(origin)-10)}.filter{$0.date > origin}
        let wide = try await Sync.measure(joined,far,Settings()) {_ in}
        precondition(abs((wide[0].offset ?? 0)-offset-10) < 0.02)
        // Shots unrelated to the video must not produce an offset.
        let random = [2.1,7.9,13.2,22.7,30.3].enumerated().map{photo("r\($0.offset).jpg",$0.element)}
        let refused = try await Sync.measure(joined,random,Settings()) {_ in}
        precondition(refused.allSatisfy{!$0.reliable})
        precondition(Sync.Outcome(refused,photos:random,movies:joined,settings:Settings()).settings == nil)
        for m in [a,b] {try FileManager.default.removeItem(at:m.url)}
        // Noise alone is refused, noise with a repeated delay is accepted.
        var seed:UInt64 = 7
        func dice(_ n:Int)->Int {seed = seed &* 6364136223846793005 &+ 1442695040888963407;return Int((seed>>33)%UInt64(n))}
        let key = ClockKey(take:"t",camera:"c")
        for reach in [100,375] {
            for count in [5,12,36] {
                for density in [1,4] {
                    var wrong = 0, missed = 0
                    let times = (1...count).map{Double($0)*100}, expected = times.map{Int($0*25)}
                    for _ in 0..<200 {
                        let noise = expected.map{e in (0..<reach*density/50).map{_ in Sync.Event(frame:e-reach+dice(2*reach+1),score:1)}}
                        if Sync.vote(key,times,expected,noise,25,reach:reach).reliable {wrong += 1}
                        let signal = noise.enumerated().map{$0.offset%5 < 3 ? $0.element+[Sync.Event(frame:expected[$0.offset]-25,score:9)]:$0.element}
                        let r = Sync.vote(key,times,expected,signal,25,reach:reach)
                        if abs((r.offset ?? 9)+1) > 0.05 {missed += 1}
                    }
                    precondition(wrong <= 4)
                    if count == 36 {precondition(missed <= 4)}
                }
            }
        }
    }
    static func film(_ url:URL,_ rate:FrameRate,_ range:Range<Int>,_ blacks:[Int],_ paint:(UnsafeMutableRawPointer,Int,Int)->Void = {_,_,_ in}) async throws {
        let w = 960, h = 540
        let writer = try AVAssetWriter(outputURL:url,fileType:.mp4)
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:w,AVVideoHeightKey:h])
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        writer.add(input)
        precondition(writer.startWriting())
        writer.startSession(atSourceTime:.zero)
        for n in range {
            while !input.isReadyForMoreMediaData {try await Task.sleep(nanoseconds:1_000_000)}
            var made:CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil,pixels.pixelBufferPool!,&made)
            let buffer = made!
            CVPixelBufferLockBaseAddress(buffer,[])
            let base = CVPixelBufferGetBaseAddress(buffer)!, stride = CVPixelBufferGetBytesPerRow(buffer)
            memset(base,Int32(130+n%7),stride*h)
            let black = blacks.contains{n >= $0 && n < $0+16}
            for y in 200..<290 {memset(base+y*stride+400*4,black ? 2:210,130*4)}
            paint(base,stride,n)
            CVPixelBufferUnlockBaseAddress(buffer,[])
            let i = n-range.lowerBound
            precondition(pixels.append(buffer,withPresentationTime:CMTime(value:CMTimeValue(i*rate.denominator),timescale:CMTimeScale(rate.numerator))))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime:CMTime(value:CMTimeValue(range.count*rate.denominator),timescale:CMTimeScale(rate.numerator)))
        await writer.finishWriting()
        precondition(writer.status == .completed)
    }
}
