import AppKit

extension MP4 {
    // Measured average video bitrates for the GO Ultra test (about 30% stills).
    // CRF encoding is content-dependent. This is a planning estimate, not a limit.
    struct Estimate {
        let duration:Double
        let stillSeconds:Double
        let fps:Double

        init(_ cut:Cut) {
            let rate = cut.rate?.value ?? 1
            fps = rate
            duration = Double(cut.frames)/rate
            let stillFrames = cut.segments.reduce(0) { total, segment in
                total + segment.shots.reduce(0) { $0 + $1.end - $1.frame }
            }
            stillSeconds = Double(stillFrames)/rate
        }

        func bytes(width:Int,codec:Codec)->Int64 {
            let reference:Double
            switch (width,codec) {
            case (3840,.h265): reference = 13.1
            case (3840,.h264): reference = 32
            case (_,.h265): reference = 4.7
            case (_,.h264): reference = 11
            }
            // Approximate the lower bitrate of static prints and sublinear
            // growth at higher frame rates. Audio runs throughout the timeline.
            let weightedSeconds = (duration-stillSeconds + 0.2*stillSeconds)/0.76
            let cadence = sqrt(fps/(width == 3840 ? 25 : 30))
            return Int64(((reference*weightedSeconds*cadence + 0.192*duration)*125000).rounded())
        }
    }
}

@MainActor final class MP4Options:NSObject {
    let resolution = NSPopUpButton(frame:.zero,pullsDown:false)
    let encoding = NSPopUpButton(frame:.zero,pullsDown:false)
    let sizeLabel = NSTextField(labelWithString:"")
    let estimate:MP4.Estimate
    let view:NSGridView
    var width:Int {resolution.indexOfSelectedItem == 1 ? 3840 : 1920}
    var codec:MP4.Codec {MP4.Codec.allCases[encoding.indexOfSelectedItem]}

    init(_ cut:Cut) {
        estimate = MP4.Estimate(cut)
        resolution.addItems(withTitles:["Full HD • 1920 × 1080","4K UHD • 3840 × 2160"])
        resolution.selectItem(at:1)
        encoding.addItems(withTitles:MP4.Codec.allCases.map(\.rawValue))
        encoding.selectItem(withTitle:MP4.Codec.h265.rawValue)
        let note = NSTextField(labelWithString:"Stima indicativa del solo MP4, esclusi i file temporanei.")
        note.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        sizeLabel.font = .monospacedDigitSystemFont(ofSize:13,weight:.semibold)
        view = NSGridView(views:[
            [NSTextField(labelWithString:"Risoluzione"),resolution],
            [NSTextField(labelWithString:"Codec video"),encoding],
            [NSTextField(labelWithString:"Dimensione stimata"),sizeLabel],
            [note,NSGridCell.emptyContentView]
        ])
        super.init()
        view.row(at:3).mergeCells(in:NSRange(location:0,length:2))
        view.column(at:0).xPlacement = .trailing
        view.column(at:1).xPlacement = .fill
        view.rowSpacing = 8
        view.columnSpacing = 12
        for button in [resolution,encoding] {
            button.target = self
            button.action = #selector(refresh)
        }
        refresh()
        view.setFrameSize(view.fittingSize)
    }
    @objc func refresh() {
        let bytes = estimate.bytes(width:width,codec:codec)
        sizeLabel.stringValue = "Circa " + ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
    }
}
