import AppKit
import AVFoundation
import ImageIO

struct FrameRate:Hashable,Codable {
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

struct Media: Identifiable, Hashable, Codable {
    var url: URL
    var date: Date
    var source: String
    var duration = 0.0
    var info = ""
    var audio = false
    var rate:FrameRate?
    var camera = ""
    // The EXIF time includes fractions of a second.
    var precise = false
    // Clips split by the camera during one recording share the same take.
    var take = ""
    var id: URL { url }
    var name: String { url.lastPathComponent }
    // The file starts exactly where the previous one of the same take ends.
    static let continuation = "Continuazione"
    var continues: Bool { source == Media.continuation }
}
struct ClockKey:Hashable,Codable {
    let take:String
    let camera:String
}
struct Settings: Equatable, Codable {
    var shift = 0.0, delay = 0.0, hold = 3.0, before = 6.0, after = 5.0
    var style = PrintStyle(), shutter = Shutter.classic, entrance = Entrance.cut, trim = false
    // Measured per recording and camera. The manual shift is added on top.
    var offsets = [ClockKey:Double]()
    func offset(_ key:ClockKey)->Double {shift+(offsets[key] ?? 0)}
    func offset(_ movie:Media,_ photo:Media)->Double {offset(ClockKey(take:movie.take,camera:photo.camera))}
    /// Makes the photo coincide with a moment of the movie. With several measured
    /// clocks it corrects only the one involved, leaving the others untouched.
    mutating func align(_ photo:Media,_ movie:Media,at seconds:Double) {
        let value = movie.date.timeIntervalSince(photo.date)+seconds
        if offsets.isEmpty {shift = value}
        else {offsets[ClockKey(take:movie.take,camera:photo.camera)] = value-shift}
    }
}
struct Shot: Identifiable, Codable {
    let photo: Media
    let frame: Int
    var end: Int
    var id: URL { photo.url }
}
struct Segment: Codable {
    var movie: Media
    var start: Int, end: Int
    var shots: [Shot]
}
struct Cut: Codable {
    let rate:FrameRate?
    var segments: [Segment] = []
    var missing: [Media] = []
    /// Photos preceded by less than one second of footage after the previous one.
    var crowded: [Media] = []
    /// Photos taken less than one second after a recording starts.
    var early: [Media] = []
    var count: Int { segments.reduce(0){$0+$1.shots.count} }
    var frames: Int { segments.reduce(0){$0+$1.end-$1.start} }
    init(_ movies:[Media], _ photos:[Media], _ s: Settings) {
        rate = movies.first?.rate
        guard let rate, movies.allSatisfy({$0.rate == rate}) else {return}
        let f = rate.value
        func frames(_ x:Double)->Int { Int((x*f).rounded()) }
        var hits = [(photo:Media,movie:Media,at:Int)]()
        for p in photos {
            func time(_ m:Media)->Double {p.date.timeIntervalSince(m.date)+s.offset(m,p)}
            guard let m = movies.last(where:{time($0) >= 0 && time($0) < $0.duration}) else { missing.append(p); continue }
            hits.append((p,m,frames(time(m)+s.delay)))
        }
        // Offsets can differ between cameras, so order by position and not by EXIF time.
        hits.sort{($0.at,$0.photo.date,$0.photo.name) < ($1.at,$1.photo.date,$1.photo.name)}
        var groups = [URL:[Shot]]()
        for (p,m,at) in hits {
            let end = min(rate.total(m.duration),at+frames(s.hold))
            guard at < end else { missing.append(p); continue }
            var list = groups[m.url] ?? []
            if let last = list.last, last.frame == at { missing.append(p); continue }
            list.append(Shot(photo:p,frame:at,end:end))
            groups[m.url] = list
        }
        for (i,m) in movies.enumerated() {
            // Split files of one recording follow each other without a scene change.
            let before = i > 0 && m.continues && movies[i-1].take == m.take ? movies[i-1] : nil
            for (j,shot) in (groups[m.url] ?? []).enumerated() {
                let owner = j > 0 ? m : before
                if let owner, let last = j > 0 ? groups[m.url]![j-1] : groups[owner.url]?.last {
                    let gap = (j > 0 ? 0 : rate.total(owner.duration))+shot.frame-last.frame
                    let end = min(last.end,last.frame+Cut.room(gap,f))
                    groups[owner.url]![j > 0 ? j-1 : groups[owner.url]!.count-1].end = end
                    if gap-(end-last.frame) < frames(1) {crowded.append(shot.photo)}
                } else if shot.frame < frames(1), before == nil || s.trim {early.append(shot.photo)}
            }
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
extension Cut {
    /// Frames available to a photo when another one follows after `gap` frames.
    /// One second of footage must show the scene of the next shot, otherwise that
    /// photo seems to belong to the previous scene. When the shots are closer the photo
    /// keeps 1.5 seconds and the rest is footage, down to a break of five frames.
    static func room(_ gap:Int,_ fps:Double)->Int {
        let tight = gap-5
        guard tight >= Int((0.6*fps).rounded()) else {return gap}
        return min(tight,max(gap-Int(fps.rounded()),Int((1.5*fps).rounded())))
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
        let digits = ((ex["SubsecTimeOriginal"] ?? ex["SubSecTimeOriginal"]) as? String ?? "").filter{("0"..."9").contains($0)}
        let sub = Double("0."+digits) ?? 0
        let model = ((props["{TIFF}"] as? [String:Any])?["Model"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        let date = fmt.date(from:ex["DateTimeOriginal"] as? String ?? "")?.addingTimeInterval(sub)
        var parts = [String]()
        if let x = ex["FocalLength"] as? Double { parts.append(String(format:"%.0f mm",x)) }
        if let x = ex["FNumber"] as? Double { parts.append(String(format:"ƒ/%g",x)) }
        if let x = ex["ExposureTime"] as? Double, x > 0 { parts.append(x < 1 ? String(format:"1/%.0f s",1/x) : "\(x) s") }
        if let x = (ex["ISOSpeedRatings"] as? [NSNumber])?.first { parts.append("ISO \(x)") }
        guard let stamp = date ?? (try? url.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate else { return nil }
        return Media(url:url,date:stamp,source:date == nil ? "Data file" : "EXIF",info:parts.joined(separator:"     "),camera:model,precise:date != nil && !digits.isEmpty)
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
        return Media(url:url,date:stamp,source:date == nil ? "Data file" : "QuickTime", duration:duration,audio:audio,rate:rate,take:url.path)
    }
    /// Chains the clips of a recording split by the camera, for example
    /// VID_20261213_085546_005 and _006. The date written in the following clips
    /// can be seconds away from the real one, so it comes from the frames before.
    static func join(_ movies:[Media]) -> [Media] {
        func parts(_ m:Media)->(stamp:String,index:Int)? {
            guard let x = m.name.firstMatch(of:#/(\d{8}_\d{6})_(\d+)\.[^.]+$/#), let i = Int(x.2) else {return nil}
            return (String(x.1),i)
        }
        var list = movies.sorted{($0.date,parts($0)?.index ?? 0,$0.name) < ($1.date,parts($1)?.index ?? 0,$1.name)}
        for i in list.indices.dropFirst() {
            let last = list[i-1]
            guard let a = parts(last), let b = parts(list[i]), a.stamp == b.stamp, b.index == a.index+1,
                  let rate = last.rate, list[i].rate == rate else {continue}
            let next = last.date.addingTimeInterval(Double(rate.total(last.duration))/rate.value)
            // A larger distance means a missing clip, not an inaccurate date.
            guard abs(next.timeIntervalSince(list[i].date)) < 10 else {continue}
            list[i].date = next
            list[i].take = last.take
            list[i].source = Media.continuation
        }
        return list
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
        return (join(movies),photos.sorted{$0.date<$1.date},errors)
    }
    static func image(_ u:URL, _ size:Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary) else {return nil}
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }
}
