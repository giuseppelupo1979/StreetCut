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
        precondition(breaks(series([2])) == [5] && series([2]).crowded.map(\.name) == ["s1.jpg"])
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
        let dest = try Export.write(split,s,URL(fileURLWithPath:CommandLine.arguments[1]))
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
        let silent = try Export.write(split,s,folder)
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
                    try await MP4.write(plan,config,video,width:width,codec:codec) {_ in}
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
        print(dest.path)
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
    static func film(_ url:URL,_ rate:FrameRate,_ range:Range<Int>,_ blacks:[Int]) async throws {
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
