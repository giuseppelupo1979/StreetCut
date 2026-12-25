import Accelerate
import AppKit
import AVFoundation

extension MP4 {
    /// Outcome of the checks on the finished file, before it replaces the destination.
    struct Report {
        var frames = 0
        var photos = 0, clicks = 0
        /// Photos that do not look like their print where they should be visible.
        var wrong = [String]()
        /// Clicks found away from their photo.
        var late = [String]()
        /// Clicks covered by other sounds: nothing can be said about them.
        var unheard = 0
        /// Clicks distorted by an already loud recording.
        var loud = 0
        var good:Bool {wrong.isEmpty && late.isEmpty}
        var note:String {
            func names(_ list:[String])->String {list.prefix(4).joined(separator:", ")+(list.count > 4 ? " e altre \(list.count-4)":"")}
            var text = "File controllato: \(frames.formatted()) fotogrammi, foto a posto \(photos-wrong.count) su \(photos)"
            if clicks > 0 {text += ", clic a posto \(clicks-late.count-unheard) su \(clicks)"}
            text += "."
            if !wrong.isEmpty {text += " Controlla le foto: "+names(wrong)+"."}
            if !late.isEmpty {text += " Controlla i clic di: "+names(late)+"."}
            if unheard > 0 {text += unheard == 1 ? " Un clic è coperto dai rumori e non è misurabile.":" \(unheard) clic sono coperti dai rumori e non sono misurabili."}
            if loud > 0 {text += (loud == 1 ? " Un clic satura":" \(loud) clic saturano")+" l’audio: prova il clic Discreto."}
            return text
        }
    }

    static func check(_ url:URL,_ job:Job,progress:@escaping (Double)->Void) async throws -> Report {
        let cut = job.cut, rate = cut.rate!
        func broken(_ reason:String)->Failure {Failure(message:"Il file esportato non supera il controllo: "+reason+". Il risultato non è stato salvato. Premi Elimina le parti ed esporta di nuovo.")}
        let asset = AVURLAsset(url:url)
        guard let video = try await asset.loadTracks(withMediaType:.video).first,
              let audio = try await asset.loadTracks(withMediaType:.audio).first else {throw broken("manca una traccia")}
        let size = try await video.load(.naturalSize)
        guard Int(size.width) == job.width, Int(size.height) == job.width*9/16 else {throw broken("la risoluzione è diversa")}
        let wanted = Double(cut.frames)/rate.value
        for track in [video,audio] {
            let length = try await track.load(.timeRange).duration.seconds
            guard abs(length-wanted) < 0.1 else {throw broken(String(format:"durata %.2f s invece di %.2f s",length,wanted))}
        }
        // Every frame must be there, at its own time.
        let reader = try AVAssetReader(asset:asset)
        let samples = AVAssetReaderTrackOutput(track:video,outputSettings:nil)
        samples.alwaysCopiesSampleData = false
        reader.add(samples)
        guard reader.startReading() else {throw reader.error ?? broken("il video non è leggibile")}
        var seen = [Bool](repeating:false,count:cut.frames), count = 0
        while let sample = samples.copyNextSampleBuffer() {
            let n = CMSampleBufferGetNumSamples(sample)
            guard n > 0 else {continue}
            try Task.checkCancellation()
            let index = Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds*rate.value).rounded())
            for i in index..<index+n where seen.indices.contains(i) {seen[i] = true}
            count += n
        }
        guard reader.status == .completed, count == cut.frames, !seen.contains(false) else {throw broken("\(count) fotogrammi invece di \(cut.frames)")}
        progress(0.3)

        var report = Report(frames:count,photos:cut.count)
        let click = job.settings.shutter == .off ? []:try await template(job.settings.shutter)
        report.clicks = click.isEmpty ? 0:cut.count
        var base = 0, done = 0
        for seg in cut.segments {
            for shot in seg.shots {
                try Task.checkCancellation()
                let at = base+shot.frame-seg.start, end = base+min(shot.end,seg.end)-seg.start
                if try await !shows(url,rate,at,end,shot.photo,job.settings) {report.wrong.append(shot.photo.name)}
                if !click.isEmpty {
                    let result = try await delay(asset,audio,click,Double(at)/rate.value,Double(end-at)/rate.value)
                    if result.likeness < 0.5 {report.unheard += 1}
                    else if abs(result.seconds) > 0.03 {report.late.append(shot.photo.name)}
                }
                done += 1
                progress(0.3+0.7*Double(done)/Double(cut.count))
            }
            base += seg.end-seg.start
        }
        return report
    }

    /// Compares the photo with the middle of its interval, inside the picture.
    private static func shows(_ url:URL,_ rate:FrameRate,_ at:Int,_ end:Int,_ photo:Media,_ s:Settings) async throws -> Bool {
        let w = 384, h = 216, middle = at+(end-at)/2
        let buffer = try await Footage(url,rate,first:middle,count:1,width:w).frame()
        let rep = try Export.render(photo,s.style,width:w)
        guard let print = rep.bitmapData, let image = Read.image(photo.url,w) else {return false}
        let label = s.style.caption == .off ? "":photo.info
        let look = s.entrance.look(Double(middle-at)/rate.value,Double(end-at)/rate.value)
        // Row 0 is at the top. The slow zoom moves the borders by a few pixels.
        let k = Double(w)/3840, area = Export.place(image.size,s.style,label).picture
        let box = NSRect(x:area.minX*k,y:Double(h)-area.maxY*k,width:area.width*k,height:area.height*k).insetBy(dx:area.width*k*0.1,dy:area.height*k*0.1)
        CVPixelBufferLockBaseAddress(buffer,.readOnly)
        defer {CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
        let frame = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to:UInt8.self), stride = CVPixelBufferGetBytesPerRow(buffer)
        // Blocks of 8 pixels: the exact sharpness does not matter.
        var difference = 0.0, blocks = 0
        for y in Swift.stride(from:Int(box.minY),to:Int(box.maxY)-8,by:8) {
            for x in Swift.stride(from:Int(box.minX),to:Int(box.maxX)-8,by:8) {
                for c in 0..<3 {
                    var a = 0, b = 0
                    for j in 0..<8 {
                        for i in 0..<8 {
                            // The print scales around the centre of the frame.
                            let u = Int((Double(x+i-w/2)*look.scale).rounded())+w/2, v = Int((Double(y+j-h/2)*look.scale).rounded())+h/2
                            a += Int(frame[v*stride+u*4+2-c])
                            b += Int(print[(y+j)*rep.bytesPerRow+(x+i)*4+c])
                        }
                    }
                    difference += abs(Double(a-b))/64
                }
                blocks += 1
            }
        }
        return blocks > 0 && difference/Double(3*blocks) < 10
    }

    /// The shutter sound as mono samples, without the low frequencies of the street.
    private static func template(_ shutter:Shutter) async throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer {try? FileManager.default.removeItem(at:url)}
        _ = try shutter.write(url)
        let asset = AVURLAsset(url:url)
        guard let track = try await asset.loadTracks(withMediaType:.audio).first else {return []}
        return sharp(try listen(asset,track,.zero,.positiveInfinity))
    }
    private static func listen(_ asset:AVAsset,_ track:AVAssetTrack,_ start:CMTime,_ length:CMTime) throws -> [Float] {
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:48000,AVNumberOfChannelsKey:1,
            AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsNonInterleaved:false,AVLinearPCMIsBigEndianKey:false])
        reader.add(output)
        reader.timeRange = CMTimeRange(start:start,duration:length)
        guard reader.startReading() else {throw reader.error ?? CocoaError(.fileReadCorruptFile)}
        var values = [Float]()
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else {continue}
            var part = [Float](repeating:0,count:CMBlockBufferGetDataLength(block)/4)
            _ = part.withUnsafeMutableBytes{CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:$0.count,destination:$0.baseAddress!)}
            values += part
        }
        return values
    }
    /// Fourth-order high-pass filter at 2.5 kHz.
    private static func sharp(_ x:[Float])->[Float] {
        let w = 2*Double.pi*2500/48000, alpha = sin(w)/(2*0.7071), c = cos(w), a0 = 1+alpha
        let b = [(1+c)/2/a0,-(1+c)/a0,(1+c)/2/a0], a = [-2*c/a0,(1-alpha)/a0]
        var out = x
        for _ in 0..<2 {
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            for i in out.indices {
                let v = Double(out[i]), y = b[0]*v+b[1]*x1+b[2]*x2-a[0]*y1-a[1]*y2
                x2 = x1;x1 = v;y2 = y1;y1 = y
                out[i] = Float(y)
            }
        }
        return out
    }
    /// Where the click really is around `time`, and how much it resembles the original.
    private static func delay(_ asset:AVAsset,_ track:AVAssetTrack,_ click:[Float],_ time:Double,_ shown:Double) async throws -> (seconds:Double,likeness:Double) {
        let window = 0.15, before = min(window,time)
        let length = min(click.count,Int(shown*48000))
        // The extra start lets the filter settle.
        let lead = min(0.05,time-before)
        let begin = Int(((time-before-lead)*48000).rounded())
        let sound = sharp(try listen(asset,track,CMTime(value:CMTimeValue(begin),timescale:48000),
                                     CMTime(value:CMTimeValue(Int((lead+before+window)*48000)+length),timescale:48000)))
        let skip = Int(lead*48000), lags = min(Int((before+window)*48000),sound.count-skip-length)
        guard length > 0, lags > 0 else {return (0,0)}
        var match = [Float](repeating:0,count:lags), power:Float = 0
        vDSP_svesq(click,1,&power,vDSP_Length(length))
        sound.withUnsafeBufferPointer{vDSP_conv($0.baseAddress!+skip,1,click,1,&match,1,vDSP_Length(lags),vDSP_Length(length))}
        var energy = sound[skip..<skip+length].reduce(0.0){$0+Double($1*$1)}
        var best = (lag:0,value:-1.0)
        for i in 0..<lags {
            let value = Double(match[i])/max(1e-9,(energy*Double(power)).squareRoot())
            if value > best.value {best = (i,value)}
            energy = max(0,energy+Double(sound[skip+i+length]*sound[skip+i+length])-Double(sound[skip+i]*sound[skip+i]))
        }
        return (Double(begin+skip+best.lag)/48000-time,best.value)
    }
}
