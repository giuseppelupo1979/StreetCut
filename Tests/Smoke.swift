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
        var s = Settings()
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
                    precondition(CMFormatDescriptionGetMediaSubType(formats[0]) == (codec == .h265 ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264))
                }
            }
        }
        print(dest.path)
    }
}
