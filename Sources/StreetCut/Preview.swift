import AppKit
import AVFoundation
import SwiftUI

// Keep the video surface independent of the AVKit SwiftUI overlay.
final class PlaybackSurface: NSView {
    let videoLayer = AVPlayerLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        videoLayer.videoGravity = .resizeAspect
        videoLayer.backgroundColor = NSColor.black.cgColor
        layer = videoLayer
        wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }
}
struct MoviePreview: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> PlaybackSurface {
        let surface = PlaybackSurface(frame: .zero)
        surface.videoLayer.player = player
        return surface
    }
    func updateNSView(_ surface: PlaybackSurface, context: Context) {
        if surface.videoLayer.player !== player { surface.videoLayer.player = player }
    }
    static func dismantleNSView(_ surface: PlaybackSurface, coordinator: ()) {
        surface.videoLayer.player = nil
    }
}

struct PrintPreview:View {
    struct Request:Equatable {
        let photo:Media
        let style:PrintStyle
    }
    let request:Request
    let visible:Bool
    let onDisplay:()->Void
    @LocalState private var rendered:Request?
    @LocalState private var image:NSImage?
    var body:some View {
        ZStack {
            if visible, rendered == request, let image {
                Color.black
                Image(nsImage:image).resizable().scaledToFit()
            }
        }
        .allowsHitTesting(false)
        .task(id:request) {
            let input = request
            let cg = await Task.detached {
                try? Export.render(input.photo,input.style,width:1920).cgImage
            }.value
            guard !Task.isCancelled else {return}
            if let cg {
                image = NSImage(cgImage:cg,size:NSSize(width:1920,height:1080))
            } else {image = nil}
            rendered = input
        }
        .onChange(of:visible && rendered == request && image != nil ? request.photo.url : nil) {
            if visible && rendered == request && image != nil {onDisplay()}
        }
    }
}
