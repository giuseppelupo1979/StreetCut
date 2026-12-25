import UniformTypeIdentifiers
import Combine
import SwiftUI
import AVFoundation
typealias LocalState<Value> = SwiftUI.State<Value>

@main struct StreetCutApp: App {
    var body: some Scene {
        WindowGroup("StreetCut") {
            Editor().frame(minWidth:1080,minHeight:690).preferredColorScheme(.dark).tint(.orange)
        }.defaultSize(width:1300,height:880)
    }
}
struct Still:View {
    let url:URL
    let size:Int
    @LocalState private var bitmap:NSImage?
    var body:some View {
        Group {
            if let bitmap {Image(nsImage:bitmap).resizable().scaledToFit()}
            else {Color.black}
        }.task(id:url) {
            let result = await Task.detached {Read.image(url,size)}.value
            if !Task.isCancelled {bitmap = result}
        }
    }
}
struct Editor: View {
    @LocalState private var video:URL?
    @LocalState private var photos:URL?
    @LocalState private var movies = [Media]()
    @LocalState private var stills = [Media]()
    @LocalState private var excluded = Set<URL>()
    @LocalState private var active:Media?
    @LocalState private var selected:Media?
    @LocalState private var player = AVPlayer()
    @LocalState private var settings = Settings()
    @LocalState private var edits = TimingEdits()
    var invalidField:TimingInput? {edits.invalidField(in:settings)}
    @LocalState private var cut = Cut([],[],Settings())
    @LocalState private var busy = false
    @LocalState private var overlay = true
    @LocalState private var clock = 0.0
    @LocalState private var warning = ""
    @LocalState private var error = ""
    @LocalState private var output:URL?
    @LocalState private var failedItem: ObjectIdentifier?
    @LocalState private var playingIndex:Int?
    private let tick = Timer.publish(every:0.04,on:.main,in:.common).autoconnect()
    @LocalState private var clicks = ClickPlayer()
    @LocalState private var inspectPrint = false
    func listen() {
        do {try clicks.play(settings.shutter)}
        catch {self.error = "Otturatore non disponibile. " + error.localizedDescription}
    }
    var fps:Double {cut.rate?.value ?? 1}
    var upcoming:Shot? {
        let f = cut.rate?.frame(at:clock) ?? 0
        return cut.segments.first{$0.movie == active && f < $0.end}?.shots.first{f < $0.end}
    }
    var current:Shot? {
        let f = cut.rate?.frame(at:clock) ?? 0
        return cut.segments.first{$0.movie == active && f >= $0.start && f < $0.end}?.shots.first{f >= $0.frame && f < $0.end}
    }
    var length:Double {upcoming.map{Double($0.end-$0.frame)/fps} ?? 0}
    var animated:Bool {settings.entrance.animates(length)}
    /// While paused the photo is shown settled, without the flash.
    var look:Entrance.Look {
        guard let shot = upcoming else {return .init()}
        let t = clock-Double(shot.frame)/fps
        return settings.entrance.look(player.rate == 0 ? min(max(t,0.35),max(0.35,length-0.45)):max(0,t),length)
    }
    func playSegment(_ index:Int) {
        guard cut.segments.indices.contains(index) else {player.pause();playingIndex = nil;return}
        let seg = cut.segments[index]
        show(seg.movie,Double(seg.start)/fps)
        playingIndex = index
        overlay = true
        player.play()
    }
    func update() {
        if playingIndex != nil {player.pause();playingIndex = nil}
        cut = Cut(movies,stills.filter{!excluded.contains($0.url)},settings)
    }
    func choose() -> URL? {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        return p.runModal() == .OK ? p.url : nil
    }
    func show(_ m:Media,_ seconds:Double = 0) {
        inspectPrint = false
        player.pause()
        playingIndex = nil
        if active != m || failedItem != nil {failedItem = nil; player.replaceCurrentItem(with:AVPlayerItem(url:m.url));active = m}
        clock = max(0,min(seconds,m.duration))
        player.seek(to:CMTime(seconds:clock,preferredTimescale:m.rate?.seekScale ?? 60000),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    func load(_ v:URL,_ p:URL,demo:Bool = false) {
        busy = true
        player.pause()
        Task {
            defer {busy = false}
            do {
                let (ms,ps,bad) = try await Read.scan(v,p)
                guard let first = ms.first,!ps.isEmpty else {error = "Servono almeno un video MP4/MOV leggibile e una fotografia JPEG, HEIC, TIFF o PNG. Seleziona le cartelle che contengono direttamente i file.";return}
                if let unknown = ms.first(where:{$0.rate == nil}) {
                    error = "Frequenza non leggibile per " + unknown.name + ". Verifica il file prima di continuare."
                    return
                }
                guard ms.allSatisfy({$0.rate == first.rate}) else {
                    error = "I video hanno frequenze diverse. Per conservare gli fps originali, seleziona filmati con la stessa frequenza."
                    return
                }
                video = v; photos = p; movies = ms; stills = ps; selected = ps.first
                excluded = []; edits = TimingEdits(); settings = Settings(); output = nil
                syncNote = ""; syncFailed = false
                let fallback = (ms+ps).filter{$0.source == "Data file"}.count
                warning = demo ? "Esempio illustrato • orari ed EXIF simulati" : [fallback > 0 ? "Data file usata per \(fallback) elementi. Verifica gli orari.":"",bad.isEmpty ? "":"Illeggibili: "+bad.joined(separator:", ")].filter{!$0.isEmpty}.joined(separator:" ")
                update();show(first)
            } catch {self.error = error.localizedDescription}
        }
    }
    @LocalState private var rendering:Task<Void,Never>?
    @LocalState private var fraction = 0.0
    @LocalState private var activity = ""
    @LocalState private var pending:MP4.Job?
    @LocalState private var pendingSize = ""
    func refreshPending() {
        pending = MP4.Pending.latest()
        pendingSize = pending.map{ByteCountFormatter.string(fromByteCount:MP4.Pending.size($0),countStyle:.file)} ?? ""
    }
    @LocalState private var report:MP4.Report?
    @LocalState private var syncNote = ""
    @LocalState private var syncFailed = false
    func synchronize() {
        guard invalidField == nil else {return}
        player.pause()
        playingIndex = nil
        let films = movies, config = settings, list = stills.filter{!excluded.contains($0.url)}
        activity = "Ricerca degli scatti nel video"
        busy = true
        fraction = 0
        rendering = Task { @MainActor in
            // Asks macOS not to slow the search down while the window is hidden.
            let awake = ProcessInfo.processInfo.beginActivity(options:.userInitiated,reason:"Sincronizzazione")
            defer {ProcessInfo.processInfo.endActivity(awake); busy = false; rendering = nil}
            do {
                let results = try await Sync.background {
                    try await Sync.measure(films,list,config) { value in
                        Task { @MainActor in fraction = max(fraction,value) }
                    }
                }
                let outcome = Sync.Outcome(results,photos:list,movies:films,settings:config)
                syncNote = outcome.note
                syncFailed = !outcome.complete
                if let updated = outcome.settings {
                    edits.text[.shift] = nil
                    settings = updated
                }
            } catch is CancellationError {
                return
            } catch {self.error = error.localizedDescription}
        }
    }
    func preparePlan() -> Cut? {
        guard invalidField == nil else {return nil}
        update()
        return cut.count > 0 ? cut : nil
    }
    func exportMP4() {
        guard let plan = preparePlan() else {return}
        let config = settings
        player.pause()
        playingIndex = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "StreetCut.mp4"
        panel.title = "Esporta in MP4"
        let options = MP4Options(plan)
        panel.accessoryView = options.view
        guard panel.runModal() == .OK,let url = panel.url else {return}
        let codec = options.codec
        let width = options.width
        run(MP4.Job(cut:plan,settings:config,destination:url,width:width,codec:codec))
    }
    /// Also resumes an interrupted export: the finished parts are found by name.
    func run(_ job:MP4.Job) {
        player.pause()
        playingIndex = nil
        activity = "Esportazione MP4"
        busy = true
        fraction = 0
        report = nil
        MP4.Pending.add(job)
        rendering = Task { @MainActor in
            // Asks macOS not to sleep or slow down during a long export.
            let awake = ProcessInfo.processInfo.beginActivity(options:.userInitiated,reason:"Esportazione")
            defer {ProcessInfo.processInfo.endActivity(awake); busy = false; rendering = nil
                // Nothing to resume when no part was finished.
                if !FileManager.default.fileExists(atPath:job.folder.path) {MP4.Pending.forget(job)}
                refreshPending()}
            do {
                report = try await Sync.background {
                    try await MP4.write(job) { value,stage in
                        Task { @MainActor in
                            fraction = max(fraction,value)
                            activity = stage
                        }
                    }
                }
                MP4.Pending.forget(job)
                output = job.destination
                NSWorkspace.shared.activateFileViewerSelecting([job.destination])
            } catch is CancellationError {
                return
            } catch {self.error = error.localizedDescription}
        }
    }
    func discard(_ job:MP4.Job) {
        do {try MP4.Pending.delete(job)}
        catch {self.error = error.localizedDescription}
        refreshPending()
    }
    func export() {
        guard let plan = preparePlan(),let folder = choose() else {return}
        busy = true;player.pause()
        let config = settings
        activity = "Preparazione delle foto"
        fraction = 0
        report = nil
        rendering = Task { @MainActor in
            defer {busy = false; rendering = nil}
            do {
                let url = try await Sync.background {
                    try await Export.write(plan,config,folder) { value in
                        Task { @MainActor in fraction = max(fraction,value) }
                    }
                }
                output = url
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch is CancellationError {
                return
            } catch {self.error = error.localizedDescription}
        }
    }
    func folder(_ title:String,_ icon:String,_ url:Binding<URL?>)->some View {
        Button {
            if let dir = choose() {
                url.wrappedValue = dir
                player.pause();player.replaceCurrentItem(with:nil);active = nil;selected = nil
                movies = [];stills = [];warning = "";output = nil;syncNote = "";syncFailed = false;settings.offsets = [:];update()
            }
        } label:{
            HStack {
                Image(systemName:icon).foregroundStyle(.orange).font(.title2)
                VStack(alignment:.leading){Text(title).bold();Text(url.wrappedValue?.lastPathComponent ?? "Scegli cartella…").foregroundStyle(.secondary).lineLimit(1)}
                Spacer()
            }.padding(10).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
        }.buttonStyle(.plain).help(url.wrappedValue?.path ?? title)
    }
    var sidebar:some View {
        VStack(alignment:.leading,spacing:14) {
            Label("StreetCut",systemImage:"viewfinder").font(.title.bold()).foregroundStyle(.orange)
            folder("Video POV","video", $video)
            folder("Fotografie","photo.on.rectangle",$photos)
            Button("Analizza cartelle") {if let video,let photos {load(video,photos)}}.disabled(video == nil || photos == nil).buttonStyle(.borderedProminent)
            Button("Apri esempio • Palermo") {
                let dir = Bundle.main.resourceURL!.appendingPathComponent("Esempio")
                let root = FileManager.default.fileExists(atPath:dir.path) ? dir : URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Esempio")
                load(root.appendingPathComponent("Video"),root.appendingPathComponent("Foto"),demo:true)
            }.buttonStyle(.link)
            Divider()
            Text("FILMATI   \(movies.count)").font(.caption.bold()).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment:.leading) {
                    ForEach(movies){m in
                        Button {show(m)} label:{
                            VStack(alignment:.leading,spacing:4){
                                Text(m.name).lineLimit(1).bold()
                                Text(m.date.formatted(date:.abbreviated,time:.standard)).font(.caption)
                                Text(m.source+"  •  "+String(format:"%.1f s",m.duration)).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(8).background(active == m ? Color.orange.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !warning.isEmpty {Text(warning).font(.callout).foregroundStyle(.orange).lineLimit(5).help(warning)}
        }.padding(18).frame(width:225)
    }
    var viewer:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Button(playingIndex == nil ? "Riproduci montaggio":"Ferma montaggio"){
                    if playingIndex != nil {player.pause();playingIndex = nil} else if preparePlan() != nil {playSegment(0)}
                }.disabled(playingIndex == nil && (cut.count == 0 || invalidField != nil))
                Spacer()
                Toggle("Mostra foto",isOn:$overlay).toggleStyle(.switch)
            }
            ZStack {
                Color.black
                if active != nil {
                    MoviePreview(player:player)
                    if overlay, let photo = inspectPrint ? selected : upcoming?.photo {
                        PrintPreview(request:.init(photo:photo,style:settings.style,backing:inspectPrint || !animated),visible:inspectPrint || current != nil,look:inspectPrint ? .init():look) {
                            if !inspectPrint && player.rate > 0 {listen()}
                        }
                    }
                } else {
                    VStack(spacing:18) {
                        Image(systemName:"camera.viewfinder").font(.system(size:58)).foregroundStyle(.orange)
                        Text("Dal POV allo scatto").font(.title.bold())
                        Text("Scegli le due cartelle o apri l’esempio di Palermo.").foregroundStyle(.secondary)
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius:12)).frame(minHeight:240)
            HStack {
                Button {if player.rate == 0 {inspectPrint = false;player.play()} else {player.pause()}} label:{Image(systemName:player.rate == 0 ? "play.fill":"pause.fill")}
                Button {if let active {show(active,clock-1/fps)}} label:{Image(systemName:"backward.frame.fill")}
                Button {if let active {show(active,clock+1/fps)}} label:{Image(systemName:"forward.frame.fill")}
                Slider(value:Binding(get:{clock},set:{v in if let active {show(active,v)}}),in:0...(active?.duration ?? 1))
                Text(String(format:"%.2f s",clock)).monospacedDigit()
            }.disabled(active == nil)
            Divider()
            HStack {
                Text("Scatti   \(cut.count)/\(stills.count)").font(.headline)
                Spacer()
                if !cut.crowded.isEmpty {
                    Text(cut.crowded.count == 1 ? "1 ravvicinata":"\(cut.crowded.count) ravvicinate").foregroundStyle(.orange)
                        .help("Fra queste foto e la precedente resta meno di un secondo di video. Sembreranno scattate nella stessa scena: valuta di escluderne una.")
                }
                if !cut.early.isEmpty {
                    Text("\(cut.early.count) a inizio ripresa").foregroundStyle(.orange)
                        .help("Queste foto compaiono a meno di un secondo dall’inizio della ripresa: la loro scena si vede appena e possono sembrare scattate in quella precedente.")
                }
                Text("\(cut.missing.count) da verificare").foregroundStyle(cut.missing.isEmpty ? Color.secondary:.orange)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing:10) {
                    ForEach(stills){p in
                        VStack(alignment:.leading,spacing:4){
                            Button {
                                selected = p
                                if let seg = cut.segments.first(where:{$0.shots.contains(where:{$0.id == p.url})}),let shot = seg.shots.first(where:{$0.id == p.url}) {
                                    show(seg.movie,Double(shot.frame)/fps-settings.delay)
                                }
                            } label:{Still(url:p.url,size:260).frame(width:128,height:76).background(.black)}.buttonStyle(.plain)
                            Toggle(p.name,isOn:Binding(get:{!excluded.contains(p.url)},set:{yes in if yes {excluded.remove(p.url)} else {excluded.insert(p.url)};update()})).lineLimit(1).frame(width:128,alignment:.leading)
                            let note = cut.crowded.contains(p) ? " • ravvicinata":cut.early.contains(p) ? " • inizio ripresa":""
                            Text(cut.missing.contains(p) ? "Da verificare":p.date.formatted(date:.omitted,time:.standard)+note).font(.caption).lineLimit(1).foregroundStyle(cut.missing.contains(p) || !note.isEmpty ? Color.orange:.secondary)
                        }.padding(6).background(selected == p ? Color.orange.opacity(0.23):Color.white.opacity(0.04),in:RoundedRectangle(cornerRadius:8))
                    }
                }
            }.frame(height:151)
        }.padding(18).background(.black.opacity(0.22))
    }
    func timingText(_ field:TimingInput) -> Binding<String> {
        Binding(get:{
            edits.text[field] ?? settings[keyPath:field.key].formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
        },set:{ raw in
            var config = settings
            edits.edit(field,raw,settings:&config)
            if field == .shift {syncNote = "";syncFailed = false}
            settings = config
        })
    }
    func secondsField(_ field:TimingInput) -> some View {
        let seconds = Binding<Double>(get:{settings[keyPath:field.key]},set:{v in
            edits.text[field] = nil
            settings[keyPath:field.key] = v
        })
        return HStack {
            Text(field.rawValue)
            Spacer()
            TextField(field.rawValue,text:timingText(field))
                .labelsHidden().multilineTextAlignment(.trailing).frame(width:74)
            Text("s")
            Stepper(field.rawValue,value:seconds,in:field.minimum...86400,step:0.5).labelsHidden()
        }
    }
    func knob(_ title:String,_ value:Binding<Double>,_ range:ClosedRange<Double>,_ step:Double)->some View {
        HStack {Text(title);Spacer();Text(value.wrappedValue.formatted(.number.precision(.fractionLength(1)))+" s").monospacedDigit();Stepper("",value:value,in:range,step:step).labelsHidden()}
    }
    var inspector:some View {
        ScrollView {
        VStack(alignment:.leading,spacing:10){
            Text("Sincronizzazione").font(.title3.bold())
            if let p = selected {
                Text(p.name).lineLimit(1)
                Text(p.source+" • "+p.date.formatted(date:.numeric,time:.standard)).font(.caption).foregroundStyle(.secondary)
            }
            Button(action:synchronize) {Label("Sincronizza da solo",systemImage:"wand.and.stars").frame(maxWidth:.infinity)}
                .disabled(stills.isEmpty || movies.isEmpty || invalidField != nil)
                .help("Cerca nel video gli istanti in cui lo schermo della fotocamera diventa nero e misura la differenza fra gli orologi.")
            if !syncNote.isEmpty {
                Text(syncNote).font(.caption).foregroundStyle(syncFailed ? Color.orange:.secondary).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Text(settings.offsets.isEmpty ? "Scarto (s)":"Correzione (s)")
                TextField("Secondi",text:timingText(.shift)).frame(width:90)
                Button {edits.text[.shift] = nil;settings.shift = 0;settings.offsets = [:];syncNote = "";syncFailed = false} label:{Image(systemName:"arrow.counterclockwise")}
                    .help("Azzera la sincronizzazione")
            }
            Button("Allinea lo scatto al cursore"){
                if let p = selected,let m = active {player.pause();edits.text[.shift] = nil;syncNote = "";syncFailed = false;settings.align(p,m,at:clock)}
            }.disabled(selected == nil || active == nil)
            Text("Se preferisci farlo a mano, seleziona una foto, cerca il suo scatto nel video e allinea. "+(settings.offsets.isEmpty ? "La correzione vale per tutte le foto.":"La correzione vale per questa ripresa e questa fotocamera.")).font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Montaggio").font(.title3.bold())
            Toggle("Taglia intorno agli scatti",isOn:$settings.trim).toggleStyle(.checkbox)
            if settings.trim {
                secondsField(.before)
                secondsField(.after)
                Text(settings.after < settings.hold
                     ? "Il taglio accorcia la foto al tempo indicato dopo il clic."
                     : "Il tempo dopo il clic include la durata della foto.")
                    .font(.caption).foregroundStyle(settings.after < settings.hold ? Color.orange : .secondary)
            } else {
                Text("Video integrale con le foto sincronizzate.").font(.caption).foregroundStyle(.secondary)
            }
            knob("Durata foto",$settings.hold,0.5...20,0.5)
            knob("Ritardo",$settings.delay,0...5,0.1)
            Divider()
            Text("Fotografie").font(.title3.bold())
            Picker("Cornice",selection:$settings.style.border) {
                ForEach(Border.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }
            Picker("Dati EXIF",selection:$settings.style.caption) {
                ForEach(Caption.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }
            Picker("Comparsa",selection:$settings.entrance) {
                ForEach(Entrance.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }.help("Stacco: la foto compare e sparisce di netto. Lampo: un lampo bianco, poi la foto sul video sfocato. Nell’anteprima il video è solo scurito.")
            HStack {
                Picker("Clic",selection:$settings.shutter) {
                    ForEach(Shutter.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }
                Button {listen()} label: {Image(systemName:"speaker.wave.2")}
                    .disabled(settings.shutter == .off).help("Ascolta il clic")
            }
            Button(inspectPrint ? "Torna al video" : "Anteprima foto selezionata") {
                player.pause()
                playingIndex = nil
                overlay = true
                inspectPrint.toggle()
            }.disabled(selected == nil)
            Divider()
            LabeledContent("Frequenza originale",value:cut.rate?.label ?? "—")
            Spacer()
            if let invalidField {
                Text(invalidField.message).font(.callout).foregroundStyle(.orange)
            } else {
                Text(String(format:"Timeline  •  %.2f s",Double(cut.frames)/fps)).bold()
                if cut.count > 0 {
                    let bytes = MP4.Estimate(cut).bytes(width:3840,codec:.h265)
                    Text("4K H.265 • circa " + ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if let pending {
                VStack(alignment:.leading,spacing:6) {
                    Text("Esportazione interrotta").bold()
                    Text(pending.destination.lastPathComponent+" • parti pronte "+pendingSize)
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Riprendi"){run(pending)}.help("Continua con le foto e le impostazioni di allora.")
                        Button("Elimina le parti"){discard(pending)}.help("Libera lo spazio. Foto e filmati originali non vengono toccati.")
                    }
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(.orange.opacity(0.14),in:RoundedRectangle(cornerRadius:8))
            }
            VStack(spacing:8) {
                Button(action:export) {Text("Esporta per Final Cut Pro…").frame(maxWidth:.infinity)}
                Button(action:exportMP4) {Text("Esporta in MP4…").frame(maxWidth:.infinity)}
            }.controlSize(.large).buttonStyle(.borderedProminent).disabled(cut.count == 0 || invalidField != nil)
            if let report {
                Text(report.note).font(.caption).foregroundStyle(report.good ? Color.secondary:.orange).fixedSize(horizontal:false,vertical:true)
            }
            if let output {Button("Mostra ultima esportazione"){NSWorkspace.shared.activateFileViewerSelecting([output])}.buttonStyle(.link)}
        }.padding(18)
        }.frame(width:267)
    }
    var body: some View {
        HStack(spacing:0){sidebar;Divider();viewer;Divider();inspector}
        .disabled(busy)
        .overlay {
            if busy {
                VStack(spacing:14) {
                    if let rendering {
                        ProgressView(activity+" • "+fraction.formatted(.percent.precision(.fractionLength(0))),value:fraction).frame(width:260)
                        Button("Annulla"){rendering.cancel()}
                    } else {ProgressView("Elaborazione…")}
                }.padding(30).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
            }
        }
        .onChange(of:settings){update()}
        .onChange(of:settings.style) {
            if selected != nil && !busy {
                player.pause()
                playingIndex = nil
                overlay = true
                inspectPrint = true
            }
        }
        .onChange(of:overlay){if !overlay {inspectPrint = false}}
        .onAppear{refreshPending()}
        .onChange(of:settings.shutter,initial:true){try? clicks.prepare(settings.shutter)}
        .onReceive(tick){_ in
            if let item = player.currentItem, item.status == .failed || item.error != nil {
                if failedItem != ObjectIdentifier(item) {
                    failedItem = ObjectIdentifier(item)
                    player.pause()
                    playingIndex = nil
                    let reason = item.error?.localizedDescription ?? "Formato non riproducibile"
                    error = "Anteprima non disponibile per " + (active?.name ?? "il filmato") + ". " + reason + " Puoi selezionare un altro filmato o riprovare dalla lista."
                }
                return
            }
            let v = player.currentTime().seconds
            guard v.isFinite else {return}
            if player.rate != 0 {clock = v}
            if let i = playingIndex, cut.segments.indices.contains(i), v >= Double(cut.segments[i].end)/fps-0.005 {
                playSegment(i+1)
            }
        }
        .onDisappear{player.pause();rendering?.cancel()}
        .alert("StreetCut",isPresented:Binding(get:{!error.isEmpty},set:{_ in error = ""})){Button("OK"){error = ""}} message:{Text(error)}
    }
}
