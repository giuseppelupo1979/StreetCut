import AppKit
import AVFoundation

enum Border:String,CaseIterable,Codable {
    case paper = "Bianco caldo", white = "Bianco", graphite = "Grafite", none = "Nessuna"
    var color:NSColor {
        switch self {
        case .paper: return NSColor(srgbRed:0.988,green:0.978,blue:0.95,alpha:1)
        case .white: return .white
        case .graphite: return NSColor(white:0.17,alpha:1)
        case .none: return .black
        }
    }
}
enum Caption:String,CaseIterable,Codable {
    case classic = "Classico", mono = "Monospazio", book = "Editoriale", off = "Nascosti"
    var font:NSFont {
        switch self {
        case .mono: return .monospacedSystemFont(ofSize:55,weight:.regular)
        case .book: return NSFont(name:"Georgia",size:62) ?? .systemFont(ofSize:60)
        default: return .monospacedDigitSystemFont(ofSize:60,weight:.medium)
        }
    }
}
struct PrintStyle:Equatable,Codable {
    var border = Border.paper
    var caption = Caption.classic
}

/// How a photo appears and leaves.
enum Entrance:String,CaseIterable,Codable {
    case cut = "Stacco", flash = "Lampo"

    /// State of the flash effect, `t` seconds after the shot. The curves come from
    /// style A of the montaggio-pov-street skill.
    struct Look:Equatable {
        /// Blurred and darkened footage behind the print.
        var veil = 1.0
        var opacity = 1.0, scale = 1.0
        var flash = 0.0
    }
    static let dim = 0.45
    /// Very short photos keep the plain cut: there is no room for an animation.
    func animates(_ duration:Double)->Bool {self == .flash && duration >= 0.6}
    func look(_ t:Double,_ duration:Double)->Look {
        guard animates(duration) else {return Look()}
        func unit(_ x:Double)->Double {min(1,max(0,x))}
        func soft(_ x:Double)->Double {let v = unit(x);return v*v*(3-2*v)}
        let pace = min(1,duration/1.5)
        let enter = 1-pow(1-unit(t/(0.35*pace)),3)
        let stay = 1-soft((t-(duration-0.05-0.4*pace))/(0.4*pace))
        // The slow zoom ends inside the frame whatever the duration.
        let zoom = 0.97+min(0.012,0.03/duration)*t
        return Look(veil:enter*stay,opacity:min(1,t/0.08+0.4)*stay,scale:zoom*(0.9+0.1*enter),
                    flash:t < 0.05 ? 0.75:0.75*unit(1-(t-0.05)/0.22))
    }
}

enum Shutter:String,CaseIterable,Codable {
    case classic = "Classico", soft = "Discreto", crisp = "Secco", off = "Silenzioso"
    // Prepare the same PCM sample for playback and the connected audio clips.
    func write(_ url:URL) throws -> (frames:Int,rate:Int,channels:Int) {
        let source = try AVAudioFile(forReading:URL(fileURLWithPath:"/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Shutter.aif"))
        let format = source.processingFormat
        let rate = Int(format.sampleRate)
        source.framePosition = Int64(format.sampleRate*0.006)
        let limit = self == .crisp ? 0.105 : 0.38
        let length = AVAudioFrameCount(Double(rate)*limit)
        guard let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:length) else {throw CocoaError(.fileReadCorruptFile)}
        try source.read(into:buffer,frameCount:length)
        let n = Int(buffer.frameLength)
        guard n > 0, let data = buffer.floatChannelData else {throw CocoaError(.fileReadCorruptFile)}
        for c in 0..<Int(format.channelCount) {
            var smooth:Float = 0
            for i in 0..<n {
                let x = data[c][i]
                smooth += 0.35*(x-smooth)
                let value = self == .soft ? smooth*0.72 : self == .crisp ? (x-smooth)*2.5 : x*1.41254
                data[c][i] = min(1,max(-1,value))*min(1,Float(n-i)/Float(rate/100))
            }
        }
        let file = try AVAudioFile(forWriting:url,settings:[AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:format.sampleRate,AVNumberOfChannelsKey:Int(format.channelCount),AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false])
        try file.write(from:buffer)
        return (n,rate,Int(format.channelCount))
    }
}
final class ClickPlayer {
    private var players = [Shutter:AVAudioPlayer]()
    func prepare(_ sound:Shutter) throws {
        guard sound != .off, players[sound] == nil else {return}
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer {try? FileManager.default.removeItem(at:url)}
        _ = try sound.write(url)
        let player = try AVAudioPlayer(data:Data(contentsOf:url))
        player.prepareToPlay()
        players[sound] = player
    }
    func play(_ sound:Shutter) throws {
        try prepare(sound)
        for player in players.values {player.stop()}
        guard let player = players[sound] else {return}
        player.currentTime = 0
        if !player.play() {throw CocoaError(.fileReadUnknown)}
    }
}
