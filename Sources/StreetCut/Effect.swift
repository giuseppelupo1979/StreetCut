import AVFoundation
import CoreImage

/// Reads consecutive frames of a movie as BGRA buffers, without colour management.
/// A missing frame repeats the previous one, as the MP4 encoder does.
final class Footage {
    private let reader:AVAssetReader
    private let output:AVAssetReaderTrackOutput
    private let rate:FrameRate
    private let first:Int
    private let name:String
    let transform:CGAffineTransform
    private var index = 0
    private var held:CVPixelBuffer?
    private var next:(index:Int,buffer:CVPixelBuffer)?

    init(_ url:URL,_ rate:FrameRate,first:Int,count:Int,width:Int? = nil) async throws {
        name = url.lastPathComponent
        let asset = AVURLAsset(url:url)
        guard let track = try await asset.loadTracks(withMediaType:.video).first else {
            throw MP4.Failure(message:"Non riesco a leggere i fotogrammi di "+name+".")
        }
        transform = try await track.load(.preferredTransform)
        let start = try await track.load(.timeRange).start.seconds
        var format:[String:Any] = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]
        if let width {
            format[kCVPixelBufferWidthKey as String] = width
            format[kCVPixelBufferHeightKey as String] = width*9/16
        }
        reader = try AVAssetReader(asset:asset)
        output = AVAssetReaderTrackOutput(track:track,outputSettings:format)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        self.rate = rate
        self.first = first
        // Less than half a frame of margin keeps rounding from losing the first one.
        let begin = max(0,start+(Double(first)-0.4)/rate.value)
        reader.timeRange = CMTimeRange(start:CMTime(seconds:begin,preferredTimescale:240000),
                                       duration:CMTime(seconds:Double(count+1)/rate.value,preferredTimescale:240000))
        guard reader.startReading() else {throw reader.error ?? MP4.Failure(message:"Non riesco a leggere i fotogrammi di "+name+".")}
        offset = start
    }
    private let offset:Double
    deinit {reader.cancelReading()}

    func frame() throws -> CVPixelBuffer {
        // The reader can first return the tail of the previous frame with the time of the
        // requested one, so the last buffer for an index is the right one.
        while true {
            if let next {
                if held != nil && next.index > index {break}
                held = next.buffer
                self.next = nil
            }
            guard let sample = output.copyNextSampleBuffer() else {
                if reader.status == .failed {throw reader.error ?? MP4.Failure(message:"Lettura di "+name+" interrotta.")}
                break
            }
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else {continue}
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds-offset
            next = (Int((time*rate.value).rounded())-first,buffer)
        }
        index += 1
        guard let held else {throw MP4.Failure(message:"Non riesco a leggere i fotogrammi di "+name+".")}
        return held
    }
}

/// Draws the flash effect: the print over blurred footage, with a soft shadow.
final class FlashRenderer {
    private let size:CGSize
    private let context = CIContext(options:[.workingColorSpace:NSNull(),.outputColorSpace:NSNull(),.cacheIntermediates:false])
    private let printed:CIImage
    private let shadow:CIImage
    private let pool:CVPixelBufferPool

    init(_ photo:Media,_ style:PrintStyle,width:Int) throws {
        size = CGSize(width:width,height:width*9/16)
        guard let cg = try Export.render(photo,style,width:width,backing:false).cgImage else {throw CocoaError(.fileReadCorruptFile)}
        printed = CIImage(cgImage:cg,options:[.colorSpace:NSNull()])
        // The shadow is computed once, small, and then moves with the print.
        let k = 480/Double(width), unit = Double(width)/1920
        let zero = CIVector(x:0,y:0,z:0,w:0)
        let soft = printed.transformed(by:CGAffineTransform(translationX:8*unit,y:-18*unit).concatenating(CGAffineTransform(scaleX:k,y:k)))
            .applyingFilter("CIColorMatrix",parameters:["inputRVector":zero,"inputGVector":zero,"inputBVector":zero,"inputAVector":CIVector(x:0,y:0,z:0,w:0.6)])
            .applyingGaussianBlur(sigma:7)
        let small = CGRect(x:-40,y:-40,width:560,height:480*9/16+80)
        guard let baked = context.createCGImage(soft,from:small) else {throw CocoaError(.featureUnsupported)}
        shadow = CIImage(cgImage:baked,options:[.colorSpace:NSNull()])
            .transformed(by:CGAffineTransform(translationX:-40,y:-40).concatenating(CGAffineTransform(scaleX:1/k,y:1/k)))
        var made:CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil,nil,[kCVPixelBufferPixelFormatTypeKey:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey:width,
                                         kCVPixelBufferHeightKey:width*9/16,kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made)
        guard let made else {throw CocoaError(.featureUnsupported)}
        pool = made
    }

    func draw(_ buffer:CVPixelBuffer,_ transform:CGAffineTransform,_ look:Entrance.Look) throws -> CVPixelBuffer {
        let full = CGRect(origin:.zero,size:size)
        var scene = CIImage(cvPixelBuffer:buffer,options:[.colorSpace:NSNull()])
        if !transform.isIdentity {
            // Movie transforms count from the top, Core Image from the bottom.
            let flip = CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:0)
            scene = scene.transformed(by:flip.concatenating(transform).concatenating(flip))
            scene = scene.transformed(by:CGAffineTransform(translationX:-scene.extent.minX,y:-scene.extent.minY))
        }
        let ratio = min(size.width/scene.extent.width,size.height/scene.extent.height)
        if ratio != 1 {
            scene = scene.applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:ratio])
        }
        let move = CGAffineTransform(translationX:(size.width-scene.extent.width)/2,y:(size.height-scene.extent.height)/2)
        if scene.extent != full {
            scene = scene.transformed(by:move).composited(over:CIImage(color:.black)).cropped(to:full)
        }
        if look.veil > 0 {
            let k = 480/size.width
            let blurred = scene.transformed(by:CGAffineTransform(scaleX:k,y:k),highQualityDownsample:true).clampedToExtent()
                .applyingGaussianBlur(sigma:9).transformed(by:CGAffineTransform(scaleX:1/k,y:1/k)).cropped(to:full)
            scene = blend(blurred,look.veil,Entrance.dim).composited(over:scene)
        }
        if look.opacity > 0 {
            let zoom = CGAffineTransform(translationX:-size.width/2,y:-size.height/2)
                .concatenating(CGAffineTransform(scaleX:look.scale,y:look.scale))
                .concatenating(CGAffineTransform(translationX:size.width/2,y:size.height/2))
            scene = blend(shadow.transformed(by:zoom),look.opacity,1).composited(over:scene)
            scene = blend(printed.transformed(by:zoom),look.opacity,1).composited(over:scene)
        }
        if look.flash > 0 {
            scene = CIImage(color:CIColor(red:1,green:1,blue:1,alpha:look.flash)).composited(over:scene)
        }
        var made:CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil,pool,&made)
        guard let made else {throw CocoaError(.featureUnsupported)}
        context.render(scene,to:made,bounds:full,colorSpace:nil)
        return made
    }
    /// Reduces the opacity and, with `light`, the brightness of the colours.
    private func blend(_ image:CIImage,_ opacity:Double,_ light:Double)->CIImage {
        // The vectors act on straight colours, Core Image premultiplies again.
        image.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:light,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:light,z:0,w:0),
                                                        "inputBVector":CIVector(x:0,y:0,z:light,w:0),"inputAVector":CIVector(x:0,y:0,z:0,w:opacity)])
    }

    /// Renders every frame of one photo.
    static func frames(_ shot:Shot,_ movie:Media,_ s:Settings,width:Int,_ use:(Int,CVPixelBuffer) async throws -> Void) async throws {
        let rate = movie.rate!, count = shot.end-shot.frame
        let renderer = try FlashRenderer(shot.photo,s.style,width:width)
        let footage = try await Footage(movie.url,rate,first:shot.frame,count:count)
        for i in 0..<count {
            try Task.checkCancellation()
            let look = s.entrance.look(Double(i)/rate.value,Double(count)/rate.value)
            let image = try autoreleasepool {try renderer.draw(footage.frame(),footage.transform,look)}
            try await use(i,image)
        }
    }

    /// A ready-made clip for Final Cut Pro.
    static func clip(_ shot:Shot,_ movie:Media,_ s:Settings,_ url:URL) async throws {
        let width = 3840, rate = movie.rate!
        let writer = try AVAssetWriter(outputURL:url,fileType:.mov)
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:[
            AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:width,AVVideoHeightKey:width*9/16,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:Int(MP4.Codec.h264.megabits(width:width,fps:rate.value)*1_000_000)],
            AVVideoColorPropertiesKey:[AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,
                                       AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]])
        input.mediaTimeScale = rate.seekScale
        writer.movieTimeScale = rate.seekScale
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:nil)
        writer.add(input)
        guard writer.startWriting() else {throw writer.error ?? CocoaError(.fileWriteUnknown)}
        writer.startSession(atSourceTime:.zero)
        let unit = rate.seekScale/CMTimeScale(rate.numerator)
        func time(_ i:Int)->CMTime {CMTime(value:CMTimeValue(i*rate.denominator*Int(unit)),timescale:rate.seekScale)}
        do {
            try await frames(shot,movie,s,width:width) { i,image in
                while !input.isReadyForMoreMediaData && writer.status == .writing {try await Task.sleep(nanoseconds:2_000_000)}
                guard adaptor.append(image,withPresentationTime:time(i)) else {throw writer.error ?? CocoaError(.fileWriteUnknown)}
            }
        } catch {writer.cancelWriting();throw error}
        input.markAsFinished()
        writer.endSession(atSourceTime:time(shot.end-shot.frame))
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? CocoaError(.fileWriteUnknown)}
    }
}
