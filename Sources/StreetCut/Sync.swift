import AVFoundation

/// Measures the offset between the camera clock and the video clock.
///
/// When a picture is taken the rear screen of the camera goes from lit to almost
/// black within one frame and stays black for a moment. Walking produces many
/// similar events, but they fall at random. The real ones repeat with the same
/// delay from the EXIF time, so the delay shared by several shots is the offset.
enum Sync {
    static let sampleWidth = 480, cell = 4
    static let windows = [4.0,15.0]
    static let maximumShots = 40, maximumRisk = 0.005

    struct Result {
        let key:ClockKey
        let examined:Int
        var offset:Double?
        var confirmed = 0
        var chance = 0
        /// Expected number of equally good coincidences if every event were random.
        var risk = 1.0
        var reliable:Bool {offset != nil}
    }
    struct Event {
        let frame:Int
        let score:Float
    }
    struct Failure:LocalizedError {
        let message:String
        var errorDescription:String? {message}
    }

    // MARK: Clips of the same take

    /// Clips joined by `Read.join`, seen as one continuous strip of frames.
    struct Take {
        let name:String
        let clips:[(movie:Media,first:Int)]
        let rate:FrameRate
        let frames:Int
        var start:Date {clips[0].movie.date}

        static func all(_ movies:[Media]) -> [Take] {
            var names = [String](), groups = [String:[Media]]()
            for m in movies {
                if groups[m.take] == nil {names.append(m.take)}
                groups[m.take,default:[]].append(m)
            }
            return names.compactMap { name in
                guard let list = groups[name]?.sorted(by:{$0.date < $1.date}), let rate = list[0].rate else {return nil}
                var first = 0, clips = [(movie:Media,first:Int)]()
                for m in list {
                    clips.append((m,first))
                    first += rate.total(m.duration)
                }
                return Take(name:name,clips:clips,rate:rate,frames:first)
            }
        }
    }

    // MARK: Measurement

    /// One result for each take and camera with at least one usable photo.
    static func measure(_ movies:[Media],_ photos:[Media],_ settings:Settings,progress:@escaping @Sendable (Double)->Void) async throws -> [Result] {
        var jobs = [(take:Take,key:ClockKey,shots:[Double])]()
        for take in Take.all(movies) {
            let length = Double(take.frames)/take.rate.value
            // A time rounded to the second cannot reveal a sub-second offset.
            let usable = photos.filter{$0.precise && $0.source == "EXIF"}
            for (camera,list) in Dictionary(grouping:usable,by:\.camera).sorted(by:{$0.key < $1.key}) {
                let key = ClockKey(take:take.name,camera:camera)
                let shift = settings.offset(key)
                let times = list.map{$0.date.timeIntervalSince(take.start)}
                    .filter{$0+shift >= 0 && $0+shift < length}.sorted()
                if !times.isEmpty {jobs.append((take,key,spread(times,maximumShots)))}
            }
        }
        var results = [Result]()
        for (index,job) in jobs.enumerated() {
            let share = 1/Double(jobs.count), base = Double(index)*share
            var result = Result(key:job.key,examined:job.shots.count)
            if job.shots.count >= 3 {
                for (step,window) in windows.enumerated() {
                    let low = step == 0 ? 0 : 0.25, span = step == 0 ? 0.25 : 0.75
                    result = try await attempt(job.take,job.key,job.shots,settings.offset(job.key),window) {
                        progress(base+share*(low+span*$0))
                    }
                    if result.reliable {break}
                }
            }
            results.append(result)
            progress(base+share)
        }
        return results
    }

    static func spread(_ list:[Double],_ limit:Int) -> [Double] {
        list.count <= limit ? list : (0..<limit).map{list[$0*(list.count-1)/(limit-1)]}
    }

    private static func attempt(_ take:Take,_ key:ClockKey,_ shots:[Double],_ shift:Double,_ window:Double,_ progress:@escaping @Sendable (Double)->Void) async throws -> Result {
        let expected = shots.map{Int((($0+shift)*take.rate.value).rounded())}
        var found = [[Event]](repeating:[],count:shots.count)
        try await withThrowingTaskGroup(of:(Int,[Event]).self) { group in
            var next = 0, done = 0
            func add() {
                guard next < shots.count else {return}
                let i = next
                next += 1
                group.addTask {(i,try await events(take,around:expected[i],window:window))}
            }
            for _ in 0..<4 {add()}
            while let (i,list) = try await group.next() {
                found[i] = list
                done += 1
                progress(Double(done)/Double(shots.count))
                add()
            }
        }
        return vote(key,shots,expected,found,take.rate.value,reach:Int((window*take.rate.value).rounded()))
    }

    /// Accepts an offset only if it clearly beats the best random coincidence.
    static func vote(_ key:ClockKey,_ shots:[Double],_ expected:[Int],_ found:[[Event]],_ fps:Double,reach:Int) -> Result {
        var result = Result(key:key,examined:shots.count)
        var votes = [Int](repeating:0,count:2*reach+1)
        for (i,list) in found.enumerated() {
            var hit = Set<Int>()
            for e in list {
                let d = e.frame-expected[i]+reach
                for k in d-1...d+1 where votes.indices.contains(k) {hit.insert(k)}
            }
            for k in hit {votes[k] += 1}
        }
        guard let top = votes.max(), top > 0 else {return result}
        let peaks = votes.indices.filter{votes[$0] == top}
        let center = Int((Double(peaks.reduce(0,+))/Double(peaks.count)).rounded())
        result.chance = votes.indices.filter{abs($0-center) > 5}.map{votes[$0]}.max() ?? 0
        // The average vote is the noise level. Neighbouring delays share the same events.
        let noise = Double(votes.reduce(0,+))/Double(votes.count*found.count)
        result.risk = Double(votes.count)/3*tail(found.count,top,noise)
        var values = [Double]()
        for (i,list) in found.enumerated() {
            let near = list.filter{abs($0.frame-expected[i]+reach-center) <= 2}
            if let e = near.max(by:{$0.score < $1.score}) {values.append(Double(e.frame)/fps-shots[i])}
        }
        result.confirmed = values.count
        guard values.count >= 3, values.count >= result.chance+2, Double(values.count) >= 1.5*Double(result.chance), result.risk < maximumRisk else {return result}
        values.sort()
        let m = values.count/2
        let median = values.count%2 == 1 ? values[m] : (values[m-1]+values[m])/2
        result.offset = (median*1000).rounded()/1000
        return result
    }

    /// Leaves the main actor and still stops when the calling task is cancelled.
    static func background<T:Sendable>(_ work:@escaping @Sendable () async throws -> T) async throws -> T {
        let task = Task.detached(operation:work)
        return try await withTaskCancellationHandler {try await task.value} onCancel:{task.cancel()}
    }

    /// Probability of at least `k` successes in `n` independent attempts.
    static func tail(_ n:Int,_ k:Int,_ p:Double) -> Double {
        guard k > 0 else {return 1}
        guard p > 0 else {return 0}
        guard p < 1 else {return 1}
        return (k...max(k,n)).reduce(0) { sum,i in
            i > n ? sum : sum+exp(lgamma(Double(n+1))-lgamma(Double(i+1))-lgamma(Double(n-i+1))+Double(i)*log(p)+Double(n-i)*log(1-p))
        }
    }

    // MARK: Outcome

    /// Turns the measurements into settings and a sentence for the user.
    struct Outcome {
        /// Nil when nothing reliable was found: the settings stay as they were.
        var settings:Settings?
        var note = ""
        var complete = false

        init(_ results:[Result],photos:[Media],movies:[Media],settings old:Settings) {
            let good = results.filter(\.reliable)
            guard !good.isEmpty else {
                if results.isEmpty {
                    note = photos.contains{$0.precise}
                        ? "Nessuna foto cade dentro i filmati. Controlla data, ora e fuso, oppure allinea uno scatto a mano."
                        : "Le foto non contengono i centesimi di secondo. Riesportale con tutti i metadati, oppure allinea uno scatto a mano."
                } else {
                    note = "Scarto non trovato: servono almeno 3 foto, meglio 5 o più, in cui si vede lo schermo della fotocamera spegnersi. Non ho cambiato nulla, allinea uno scatto a mano."
                }
                return
            }
            var next = old
            func seconds(_ x:Double)->String {(x > 0 ? "+":"")+x.formatted(.number.precision(.fractionLength(3)))+" s"}
            func detail(_ r:Result)->String {"\(seconds(r.offset!)), confermato da \(r.confirmed) scatti su \(r.examined)"}
            // One recording and one camera: the value stays visible and editable in the field.
            let pairs = Set(movies.flatMap{m in photos.map{ClockKey(take:m.take,camera:$0.camera)}})
            if pairs.count == 1 {
                next.offsets = [:]
                next.shift = good[0].offset!
                note = "Scarto misurato "+detail(good[0])+"."
                complete = true
            } else {
                // Pairs without a measure keep the offset they had.
                for key in pairs {next.offsets[key] = old.offset(key)}
                for r in good {next.offsets[r.key] = r.offset!}
                next.shift = 0
                let takes = Take.all(movies)
                func title(_ key:ClockKey)->String {
                    let name = takes.first{$0.name == key.take}?.clips[0].movie.name ?? ""
                    return name+(key.camera.isEmpty ? "":" • "+key.camera)
                }
                var lines = good.map{title($0.key)+": "+detail($0)+"."}
                let bad = results.filter{!$0.reliable}
                lines += bad.map{title($0.key)+": scarto non trovato, controlla a mano."}
                note = lines.joined(separator:"\n")
                complete = bad.isEmpty
            }
            let vague = photos.filter{!$0.precise}.count
            if vague > 0 {note += " \(vague) foto senza centesimi: possono sbagliare fino a un secondo."}
            settings = next
        }
    }

    // MARK: Screen blackout

    static func events(_ take:Take,around center:Int,window:Double) async throws -> [Event] {
        let fps = take.rate.value
        let before = max(3,Int((0.2*fps).rounded())), after = max(6,Int((0.4*fps).rounded()))
        let reach = Int((window*fps).rounded())
        let a = max(0,center-reach-before), b = min(take.frames,center+reach+after+2)
        guard b-a >= before+after+3 else {return []}
        var grid = [Float](), rows = 0
        for clip in take.clips {
            let total = take.rate.total(clip.movie.duration)
            let x = max(a,clip.first), y = min(b,clip.first+total)
            guard x < y else {continue}
            let part = try await luma(clip.movie,x-clip.first,y-x,take.rate)
            rows = part.rows
            grid += part.values
        }
        try Task.checkCancellation()
        return blackouts(grid,columns:grid.count/max(1,rows)/(b-a),rows:rows,before:before,after:after)
            .map{Event(frame:$0.frame+a,score:$0.score)}
    }

    /// Frames where a compact, screen-sized blob drops to black and stays there.
    static func blackouts(_ grid:[Float],columns w:Int,rows h:Int,before:Int,after:Int) -> [Event] {
        let size = w*h
        guard size > 0 else {return []}
        let count = grid.count/size
        guard count > before+after+1 else {return []}
        var best = [Int:Float]()
        var mask = [Bool](repeating:false,count:size), stack = [Int]()
        grid.withUnsafeBufferPointer { g in
            for t in before..<(count-after-1) {
                var lit = 0, drop:Float = 0
                for c in 0..<size {
                    mask[c] = false
                    // Cheap rejection: most cells are never dark in the next frame.
                    guard g[(t+1)*size+c] < 20 else {continue}
                    var high:Float = 0
                    for k in t+1...t+after {high = max(high,g[k*size+c])}
                    guard high < 20 else {continue}
                    var least = Float.greatestFiniteMagnitude
                    for k in t-before..<t {least = min(least,g[k*size+c])}
                    guard least > high+18 else {continue}
                    mask[c] = true
                    lit += 1
                    drop += least-g[(t+1)*size+c]
                }
                guard lit >= 6 else {continue}
                drop /= Float(lit)
                for seed in 0..<size where mask[seed] {
                    var x0 = w, x1 = 0, y0 = h, y1 = 0, area = 0
                    stack.append(seed)
                    mask[seed] = false
                    while let c = stack.popLast() {
                        let x = c%w, y = c/w
                        area += 1
                        x0 = min(x0,x);x1 = max(x1,x);y0 = min(y0,y);y1 = max(y1,y)
                        for v in max(0,y-1)...min(h-1,y+1) {
                            for u in max(0,x-1)...min(w-1,x+1) where mask[v*w+u] {
                                mask[v*w+u] = false
                                stack.append(v*w+u)
                            }
                        }
                    }
                    let bw = x1-x0+1, bh = y1-y0+1, aspect = Double(bw)/Double(bh)
                    guard area >= 6, (4...40).contains(bw), (3...34).contains(bh),
                          Double(area) >= 0.4*Double(bw*bh), (0.45...3.2).contains(aspect) else {continue}
                    func mean(_ k:Int)->Float {
                        var sum:Float = 0
                        for y in y0...y1 {for x in x0...x1 {sum += g[k*size+y*w+x]}}
                        return sum/Float(bw*bh)
                    }
                    // Name the frame where the fall really happens.
                    let m = (t-2...t+1).map(mean)
                    let falls = [m[0]-m[1],m[1]-m[2],m[2]-m[3]]
                    let frame = t-1+falls.firstIndex(of:falls.max()!)!
                    let score = Float(area)*min(drop,60)
                    if score > best[frame] ?? 0 {best[frame] = score}
                }
            }
        }
        return best.map{Event(frame:$0.key,score:$0.value)}.sorted{$0.frame < $1.frame}
    }

    // MARK: Decoding

    /// Blurred brightness of `count` frames, reduced to a coarse grid.
    private static func luma(_ movie:Media,_ first:Int,_ count:Int,_ rate:FrameRate) async throws -> (values:[Float],rows:Int) {
        let asset = AVURLAsset(url:movie.url)
        guard let track = try await asset.loadTracks(withMediaType:.video).first else {throw unreadable(movie)}
        let natural = try await track.load(.naturalSize)
        let wide = natural.width >= natural.height
        let width = wide ? sampleWidth : sampleWidth*9/16, height = wide ? sampleWidth*9/16 : sampleWidth
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {throw unreadable(movie)}
        reader.add(output)
        // Half a frame of margin keeps rounding from losing the first frame.
        let begin = max(0,(Double(first)-0.5)/rate.value)
        reader.timeRange = CMTimeRange(start:CMTime(seconds:begin,preferredTimescale:240000),
                                       duration:CMTime(seconds:Double(count+1)/rate.value,preferredTimescale:240000))
        guard reader.startReading() else {throw reader.error ?? unreadable(movie)}
        defer {reader.cancelReading()}
        let columns = width/cell, rows = height/cell, size = columns*rows
        var values = [Float](repeating:0,count:count*size), filled = -1
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else {continue}
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let index = Int((time*rate.value).rounded())-first
            guard index >= 0 else {continue}
            guard index < count else {break}
            CVPixelBufferLockBaseAddress(buffer,.readOnly)
            defer {CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer,0) else {continue}
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer,0)
            guard CVPixelBufferGetWidthOfPlane(buffer,0) == width, CVPixelBufferGetHeightOfPlane(buffer,0) == height else {throw unreadable(movie)}
            reduce(base.assumingMemoryBound(to:UInt8.self),stride,width,height,&values,index*size,columns,rows)
            // Variable-rate recordings can skip a frame: repeat the previous one.
            if filled >= 0 && index > filled+1 {
                for k in filled+1..<index {
                    for c in 0..<size {values[k*size+c] = values[filled*size+c]}
                }
            }
            filled = max(filled,index)
        }
        if reader.status == .failed {throw reader.error ?? unreadable(movie)}
        guard filled >= 0 else {throw unreadable(movie)}
        if filled < count-1 {
            for k in filled+1..<count {
                for c in 0..<size {values[k*size+c] = values[filled*size+c]}
            }
        }
        return (values,rows)
    }

    /// Mean of a 9 × 7 window every four pixels, enough to hide icons and grain.
    private static func reduce(_ p:UnsafePointer<UInt8>,_ stride:Int,_ width:Int,_ height:Int,_ out:inout [Float],_ at:Int,_ columns:Int,_ rows:Int) {
        for r in 0..<rows {
            let cy = r*cell+cell/2
            for c in 0..<columns {
                let cx = c*cell+cell/2
                var sum = 0
                for y in cy-3...cy+3 {
                    let line = p+min(height-1,max(0,y))*stride
                    for x in cx-4...cx+4 {sum += Int(line[min(width-1,max(0,x))])}
                }
                out[at+r*columns+c] = Float(sum)/63
            }
        }
    }
    private static func unreadable(_ m:Media) -> Failure {
        Failure(message:"Non riesco a leggere i fotogrammi di "+m.name+".")
    }
}
