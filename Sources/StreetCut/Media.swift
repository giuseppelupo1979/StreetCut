import AppKit
import AVFoundation
import ImageIO

struct FrameRate:Hashable {
    let numerator:Int
    let denominator:Int
    init(_ n:Int,_ d:Int = 1) {
        precondition(n > 0 && d > 0)
        var a = n, b = d
        while b != 0 { (a,b) = (b,a%b) }
        numerator = n/a
        denominator = d/a
    }
    static func detect(_ nominal:Float,_ interval:CMTime?) -> FrameRate? {
        let hz = Double(nominal)
        if let t = interval, t.isNumeric, t.value > 0, t.timescale > 0,
           t.value <= Int32.max, 1/t.seconds <= 1000,
           !hz.isFinite || hz <= 0 || abs(1/t.seconds-hz) < 0.0001 {
            return FrameRate(Int(t.timescale),Int(t.value))
        }
        guard hz.isFinite, hz > 0, hz <= 1000 else {return nil}
        for n in [24000,30000,48000,60000,120000,240000] where abs(hz-Double(n)/1001) < 0.001 {
            return FrameRate(n,1001)
        }
        return FrameRate(max(1,Int((hz*1000).rounded())),1000)
    }
    var value:Double {Double(numerator)/Double(denominator)}
    var label:String {value.formatted(.number.precision(.fractionLength(0...3)))+" fps"}
    var seekScale:CMTimeScale {CMTimeScale(numerator * max(1,60000/numerator))}
    var ratio:String {"\(numerator)/\(denominator)"}
    func time(_ frames:Int)->String {"\(frames*denominator)/\(numerator)s"}
    func samples(_ frames:Int,_ hz:Int)->Int {Int((Double(frames)*Double(hz)/value).rounded())}
    func total(_ seconds:Double)->Int {Int(seconds*value+0.00001)}
    func frame(at seconds:Double)->Int {Int((seconds*value+0.000001).rounded(.down))}
}

struct Media: Identifiable, Hashable {
    var url: URL
    var date: Date
    var source: String
    var duration = 0.0
    var info = ""
    var audio = false
    var rate:FrameRate?
    var id: URL { url }
    var name: String { url.lastPathComponent }
}
struct Settings: Equatable {
    var shift = 0.0, delay = 0.2, hold = 3.0, before = 6.0, after = 5.0
    var style = PrintStyle(), shutter = Shutter.classic, trim = false
}
struct Shot: Identifiable {
    let photo: Media
    let frame: Int
    var end: Int
    var id: URL { photo.url }
}
struct Segment {
    var movie: Media
    var start: Int, end: Int
    var shots: [Shot]
}
struct Cut {
    let rate:FrameRate?
    var segments: [Segment] = []
    var missing: [Media] = []
    var count: Int { segments.reduce(0){$0+$1.shots.count} }
    var frames: Int { segments.reduce(0){$0+$1.end-$1.start} }
    init(_ movies:[Media], _ photos:[Media], _ s: Settings) {
        rate = movies.first?.rate
        guard let rate, movies.allSatisfy({$0.rate == rate}) else {return}
        let f = rate.value
        func frames(_ x:Double)->Int { Int((x*f).rounded()) }
        var groups = [URL:[Shot]]()
        for p in photos.sorted(by: {$0.date < $1.date}) {
            let time = p.date.addingTimeInterval(s.shift)
            guard let m = movies.last(where: {time >= $0.date && time < $0.date.addingTimeInterval($0.duration)}) else { missing.append(p); continue }
            let at = frames(time.timeIntervalSince(m.date)+s.delay)
            let end = min(rate.total(m.duration),at+frames(s.hold))
            guard at < end else { missing.append(p); continue }
            var list = groups[m.url] ?? []
            if let last = list.last, last.frame == at { missing.append(p); continue }
            if let last = list.last, last.end > at { list[list.count-1].end = at }
            list.append(Shot(photo:p,frame:at,end:end))
            groups[m.url] = list
        }
        for m in movies {
            let total = rate.total(m.duration)
            let list = groups[m.url] ?? []
            if !s.trim { segments.append(Segment(movie:m,start:0,end:total,shots:list)); continue }
            // The audible click and the first visible frame share the same timestamp.
            for var shot in list {
                let a = max(0,shot.frame-frames(s.before))
                let b = min(total,shot.frame+max(1,frames(s.after)))
                shot.end = min(shot.end,b)
                if let last = segments.last, last.movie == m && last.end >= a {
                    segments[segments.count-1].end = max(b,last.end)
                    segments[segments.count-1].shots.append(shot)
                } else { segments.append(Segment(movie:m,start:a,end:b,shots:[shot])) }
            }
        }
    }
}
enum Read {
    static func photo(_ url:URL) -> Media? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [String:Any] else {return nil}
        let ex = props["{Exif}"] as? [String:Any] ?? [:]
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let off = ex["OffsetTimeOriginal"] as? String, let zone = TimeZone(abbreviation:"GMT"+off) { fmt.timeZone = zone }
        let sub = Double("0."+((ex["SubsecTimeOriginal"] ?? ex["SubSecTimeOriginal"]) as? String ?? "0")) ?? 0
        let date = fmt.date(from:ex["DateTimeOriginal"] as? String ?? "")?.addingTimeInterval(sub)
        var parts = [String]()
        if let x = ex["FocalLength"] as? Double { parts.append(String(format:"%.0f mm",x)) }
        if let x = ex["FNumber"] as? Double { parts.append(String(format:"ƒ/%g",x)) }
        if let x = ex["ExposureTime"] as? Double, x > 0 { parts.append(x < 1 ? String(format:"1/%.0f s",1/x) : "\(x) s") }
        if let x = (ex["ISOSpeedRatings"] as? [NSNumber])?.first { parts.append("ISO \(x)") }
        guard let stamp = date ?? (try? url.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate else { return nil }
        return Media(url:url,date:stamp,source:date == nil ? "Data file" : "EXIF",info:parts.joined(separator:"     "))
    }
    static func movie(_ url:URL) async throws -> Media? {
        let a = AVURLAsset(url:url)
        let duration = try await a.load(.duration).seconds
        guard duration.isFinite, duration > 0.05, let track = try await a.loadTracks(withMediaType:.video).first else {return nil}
        let nominal = (try? await track.load(.nominalFrameRate)) ?? 0
        let interval = try? await track.load(.minFrameDuration)
        let rate = FrameRate.detect(nominal,interval)
        let audio = try await !a.loadTracks(withMediaType:.audio).isEmpty
        var date: Date?
        if let item = try? await a.load(.creationDate) {date = try? await item.load(.dateValue)}
        guard let stamp = date ?? (try? url.resourceValues(forKeys:[.creationDateKey]))?.creationDate else {return nil}
        return Media(url:url,date:stamp,source:date == nil ? "Data file" : "QuickTime", duration:duration,audio:audio,rate:rate)
    }
    static func scan(_ video:URL,_ still:URL) async throws -> ([Media],[Media],[String]) {
        var movies = [Media](), photos = [Media](), errors = [String]()
        for (dir,isVideo) in [(video,true),(still,false)] {
            let files = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])
            for file in files {
                try Task.checkCancellation()
                let ext = file.pathExtension.lowercased()
                if isVideo && ["mov","mp4","m4v"].contains(ext) {
                    if let m = try? await movie(file) {movies.append(m)} else {errors.append(file.lastPathComponent)}
                } else if !isVideo && ["jpg","jpeg","heic","tiff","tif","png"].contains(ext) {
                    if let p = photo(file) {photos.append(p)} else {errors.append(file.lastPathComponent)}
                }
            }
        }
        return (movies.sorted{$0.date<$1.date},photos.sorted{$0.date<$1.date},errors)
    }
    static func image(_ u:URL, _ size:Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary) else {return nil}
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }
}
