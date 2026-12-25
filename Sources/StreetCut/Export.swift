import AppKit
import Foundation

enum Export {
    /// With `backing` false the area around the print stays transparent.
    static func render(_ p:Media,_ style:PrintStyle,width:Int = 3840,backing:Bool = true) throws -> NSBitmapImageRep {
        guard let image = Read.image(p.url,width),
              let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:width*9/16,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
              let ctx = NSGraphicsContext(bitmapImageRep:rep) else {throw CocoaError(.fileReadCorruptFile)}
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:Double(width)/3840,y:Double(width)/3840)
        (backing ? NSColor.black:NSColor.clear).setFill()
        NSRect(x:0,y:0,width:3840,height:2160).fill(using:.copy)
        let label = style.caption == .off ? "" : p.info
        let framed = style.border != .none
        let (picture,paper) = place(image.size,style,label)
        let footer = picture.minY-paper.minY
        style.border.color.setFill()
        paper.fill()
        ctx.imageInterpolation = .high
        image.draw(in:picture)
        if !label.isEmpty {
            let ink = style.border == .graphite || !framed ? NSColor.white : NSColor(white:0.16,alpha:1)
            var attrs:[NSAttributedString.Key:Any] = [.font:style.caption.font,.foregroundColor:ink]
            let text = label as NSString
            let scale = min(1,paper.width*0.94/text.size(withAttributes:attrs).width)
            if scale < 1 {attrs[.font] = NSFont(descriptor:style.caption.font.fontDescriptor,size:style.caption.font.pointSize*scale)}
            let size = text.size(withAttributes:attrs)
            text.draw(at:NSPoint(x:paper.midX-size.width/2,y:paper.minY+(footer-size.height)/2),withAttributes:attrs)
        }
        return rep
    }
    /// Picture and paper on the 3840 × 2160 canvas, from the bottom left.
    static func place(_ size:NSSize,_ style:PrintStyle,_ label:String)->(picture:NSRect,paper:NSRect) {
        let framed = style.border != .none
        let edge:Double = framed ? 42 : 0
        let margin:Double = framed ? 50 : 0
        let footer:Double = label.isEmpty ? edge : 122
        let ratio = min((3840-2*(margin+edge))/size.width,(2160-2*margin-edge-footer)/size.height)
        let w = ratio*size.width, h = ratio*size.height
        let paper = NSRect(x:(3840-w)/2-edge,y:(2160-h-edge-footer)/2,width:w+2*edge,height:h+edge+footer)
        return (NSRect(x:paper.minX+edge,y:paper.minY+footer,width:w,height:h),paper)
    }
    static func card(_ p:Media,_ url:URL,_ style:PrintStyle) throws {
        let rep = try render(p,style)
        guard let png = rep.representation(using:.png,properties:[:]) else {throw CocoaError(.fileWriteUnknown)}
        try png.write(to:url,options:.atomic)
    }
    /// With the flash effect each photo becomes a ready-made clip, otherwise it is a still.
    static func write(_ cut:Cut,_ s:Settings,_ folder:URL,progress:@escaping @Sendable (Double)->Void = {_ in}) async throws -> URL {
        guard let rate = cut.rate, cut.frames > 0 else {throw CocoaError(.fileReadCorruptFile)}
        let fm = FileManager.default
        let base = folder.appendingPathComponent("StreetCut-"+UUID().uuidString.prefix(8))
        let bundle = base.appendingPathComponent("StreetCut.fcpxmld")
        let cards = base.appendingPathComponent("Fotografie")
        try fm.createDirectory(at:base,withIntermediateDirectories:false)
        do {
            try fm.createDirectory(at:bundle,withIntermediateDirectories:false)
            try fm.createDirectory(at:cards,withIntermediateDirectories:false)
            func time(_ i:Int)->String {rate.time(i)}
            func esc(_ str:String)->String { str.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;") }
            var resources = "<format id=\"r1\" width=\"3840\" height=\"2160\" frameDuration=\"\(time(1))\" colorSpace=\"1-1-1 (Rec. 709)\"/>\n<format id=\"r2\" name=\"FFVideoFormatRateUndefined\" colorSpace=\"1-13-1\" width=\"3840\" height=\"2160\"/>\n"
            var ids = [URL:String](), spine = "", offset = 0, index = 0
            func asset(_ u:URL,_ name:String,_ extra:String)->String {
                if let id = ids[u] { return id }
                let id = "r\(ids.count+3)"
                ids[u] = id
                resources += "<asset id=\"\(id)\" name=\"\(esc(name))\" start=\"0s\" hasVideo=\"1\" \(extra)><media-rep kind=\"original-media\" src=\"\(esc(u.absoluteString))\"/></asset>\n"
                return id
            }
            var click:(frames:Int,rate:Int,channels:Int)?
            if s.shutter != .off && cut.count > 0 {
                let url = base.appendingPathComponent("Otturatore.wav")
                let sound = try s.shutter.write(url)
                click = sound
                resources += "<asset id=\"shutter\" name=\"Otturatore\" start=\"0s\" duration=\"\(sound.frames)/\(sound.rate)s\" hasAudio=\"1\" audioSources=\"1\" audioChannels=\"\(sound.channels)\" audioRate=\"\(sound.rate)\"><media-rep kind=\"original-media\" src=\"\(esc(url.absoluteString))\"/></asset>\n"
            }
            func connect(_ shot:Shot) {
                guard let click else {return}
                let samples = min(click.frames,rate.samples(shot.end-shot.frame,click.rate))
                spine += "<audio ref=\"shutter\" lane=\"-1\" name=\"Otturatore\" start=\"0s\" offset=\"\(time(shot.frame))\" duration=\"\(samples)/\(click.rate)s\" role=\"effects\"/>\n"
            }
            for seg in cut.segments {
                let m = seg.movie
                guard fm.isReadableFile(atPath:m.url.path) else {throw CocoaError(.fileReadNoSuchFile)}
                let ref = asset(m.url.resolvingSymlinksInPath(),m.name,"videoSources=\"1\" duration=\"\(time(rate.total(m.duration)))\" hasAudio=\"\(m.audio ? 1:0)\"")
                spine += "<asset-clip ref=\"\(ref)\" name=\"\(esc(m.name))\" offset=\"\(time(offset))\" start=\"\(time(seg.start))\" duration=\"\(time(seg.end-seg.start))\">\n"
                for shot in seg.shots {
                    try Task.checkCancellation()
                    progress(Double(index)/Double(cut.count))
                    index += 1
                    if s.entrance.animates(Double(shot.end-shot.frame)/rate.value) {
                        let u = cards.appendingPathComponent(String(format:"SC-%04d.mov",index))
                        try await FlashRenderer.clip(shot,m,s,u)
                        let length = time(shot.end-shot.frame)
                        let id = asset(u,u.lastPathComponent,"format=\"r1\" videoSources=\"1\" duration=\"\(length)\"")
                        spine += "<asset-clip ref=\"\(id)\" lane=\"1\" name=\"\(esc(shot.photo.name))\" start=\"0s\" offset=\"\(time(shot.frame))\" duration=\"\(length)\"/>\n"
                        connect(shot)
                        continue
                    }
                    let u = cards.appendingPathComponent(String(format:"SC-%04d.png",index))
                    try autoreleasepool { try card(shot.photo,u,s.style) }
                    // The PNG is a still, not a zero-length movie. Only the connected
                    // video element carries its timeline duration in Final Cut.
                    let id = asset(u,u.lastPathComponent,"format=\"r2\" videoSources=\"1\"")
                    spine += "<video ref=\"\(id)\" lane=\"1\" name=\"\(esc(shot.photo.name))\" start=\"0s\" offset=\"\(time(shot.frame))\" duration=\"\(time(shot.end-shot.frame))\"/>\n"
                    connect(shot)
                }
                spine += "</asset-clip>\n"
                offset += seg.end-seg.start
            }
            let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE fcpxml>
            <fcpxml version="1.15"><resources>
            \(resources)</resources><event name="StreetCut"><project name="StreetCut • POV">
            <sequence format="r1" duration="\(time(offset))" tcStart="0s" tcFormat="NDF" audioLayout="stereo" audioRate="48k">
            <spine>\(spine)</spine></sequence></project></event></fcpxml>
            """
            try xml.write(to:bundle.appendingPathComponent("Info.fcpxml"),atomically:true,encoding:.utf8)
            return bundle
        } catch {try? fm.removeItem(at:base);throw error}
    }
}
