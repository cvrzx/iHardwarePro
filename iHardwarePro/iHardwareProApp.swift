import SwiftUI
import Combine
import UIKit
import Charts
import UniformTypeIdentifiers

@main struct iHardwareProApp: App {
    var body: some Scene { WindowGroup { Dashboard().preferredColorScheme(.dark) } }
}

@MainActor final class DashboardStore: ObservableObject {
    @Published var live: [Reading] = []
    @Published var files: [ImportedFile] = []
    @Published var error: String?
    @Published var busy = false
    @Published var revealIdentifiers = false
    @Published var autoRefresh = true
    var imported: [Reading] { files.flatMap(\.readings) }
    var all: [Reading] { live + imported }
    func refresh() { live = DeviceProbe.collect() }
    func load(_ urls: [URL]) {
        guard !busy else { return }
        busy = true
        Task {
            let results = await Task.detached(priority:.userInitiated) { urls.map { url -> Result<ImportedFile,Error> in Result { try DiagnosticImporter.load(url) } } }.value
            var errors: [String] = []
            for result in results { switch result { case .success(let f): files.append(f); case .failure(let e): errors.append(e.localizedDescription) } }
            error = errors.isEmpty ? nil : errors.joined(separator:"\n")
            busy = false
        }
    }
    func report() -> Data? {
        let safe = all.map { r -> Reading in var v = r; if v.sensitive { v.value = "[redacted]"; v.number = nil }; return v }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(Report(generated:Date(),readings:safe))
    }
}

struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data:Data) { self.data = data }
    init(configuration:ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

struct Dashboard: View {
    @StateObject private var store = DashboardStore()
    @State private var importing = false
    @State private var exporting = false
    @State private var document = JSONDocument(data:Data())
    @State private var search = ""
    @Environment(\.scenePhase) private var phase
    let timer = Timer.publish(every: 10, on:.main, in:.common).autoconnect()
    let accent = Color(red:0.22,green:0.74,blue:0.97)
    let categories: [(String,String,Color)] = [("Device","iphone",.cyan),("Battery & Power","battery.100.bolt",.green),("Display & Touch","display",.cyan),("Processor & Memory","cpu",.purple),("Storage","internaldrive",.purple),("Cameras","camera",.orange),("Face ID & TrueDepth","faceid",.green),("Sensors","sensor.tag.radiowaves.forward",.yellow),("Parts & Service","wrench.and.screwdriver",.cyan)]
    var body: some View {
        TabView {
            NavigationStack { overview.navigationTitle("iHardware Pro").toolbar { ToolbarItem(placement:.navigationBarTrailing) { Button { store.refresh() } label: { Image(systemName:"arrow.clockwise") }.accessibilityLabel("Refresh live readings") } } }.tabItem { Label("Overview",systemImage:"square.grid.2x2") }
            NavigationStack { sensorPage.navigationTitle("Sensors") }.tabItem { Label("Sensors",systemImage:"thermometer.medium") }
            NavigationStack { hardware.navigationTitle("Hardware") }.tabItem { Label("Hardware",systemImage:"cpu") }
            NavigationStack { logs.navigationTitle("Logs") }.tabItem { Label("Logs",systemImage:"externaldrive") }
            NavigationStack { settings.navigationTitle("Settings") }.tabItem { Label("Settings",systemImage:"gearshape") }
        }.tint(accent)
            .task { store.refresh() }
            .onReceive(timer) { _ in if store.autoRefresh && phase == .active { store.refresh() } }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.data],allowsMultipleSelection:true) { result in
                switch result { case .success(let urls): store.load(urls); case .failure(let e): store.error = e.localizedDescription }
            }
            .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"iHardwarePro-Report") { result in if case .failure(let e) = result { store.error = e.localizedDescription } }
            .alert("Diagnostic import or export",isPresented:Binding(get:{store.error != nil},set:{ if !$0 {store.error = nil} })) { Button("OK",role:.cancel) { store.error = nil } } message: { Text(store.error ?? "") }
    }
    func latest(_ name:String) -> Reading? {
        let values = store.all.filter { $0.name == name }
        return values.filter { $0.date != nil }.max(by:{ ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }) ?? values.last
    }
    var overview: some View {
        ScrollView { VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.center,spacing:15) {
                Image(systemName:"iphone").font(.system(size:40,weight:.light)).foregroundStyle(accent)
                VStack(alignment:.leading,spacing:5) { Text(latest("Model identifier")?.display ?? "iPhone").font(.title2.bold()); Text(latest("System")?.display ?? "Detecting device…").foregroundStyle(.secondary).font(.subheadline); Text("Read-only hardware diagnostics").font(.caption).foregroundStyle(.secondary) }
                Spacer()
            }.panel()
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12) {
                metric("CPU temperature",icon:"cpu",color:.yellow)
                metric("GPU temperature",icon:"thermometer.medium",color:.orange)
                metric("Battery temperature",icon:"battery.100",color:.green)
                metric("Charging power",icon:"bolt.fill",color:accent)
                metric("Battery level",icon:"battery.75",color:.green)
                metric("Thermal state",icon:"thermometer",color:.orange)
            }
            thermalChart
            VStack(alignment:.leading,spacing:0) {
                Text("Hardware inspector").font(.headline).padding(.bottom,6)
                ForEach(categories,id:\.0) { c in
                    NavigationLink { categoryPage(c.0) } label: { HStack { Image(systemName:c.1).foregroundStyle(c.2).frame(width:30); Text(c.0).foregroundStyle(.primary); Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary) }.padding(.vertical,11) }.buttonStyle(.plain)
                    if c.0 != categories.last?.0 { Divider() }
                }
            }.panel()
            Button { importing = true } label: { Label("Import diagnostic files",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).disabled(store.busy)
            Text("Restricted readings appear only when supported diagnostic data is imported. No estimates or simulated sensor readings.").font(.caption).foregroundStyle(.secondary)
        }.padding() }
    }
    func metric(_ name:String, icon:String,color:Color) -> some View {
        let r = latest(name)
        return VStack(alignment:.leading,spacing:9) {
            Image(systemName:icon).foregroundStyle(color).font(.title3)
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(r?.display ?? "—").font(.title2.bold()).monospacedDigit().foregroundStyle(r == nil ? Color.secondary : color).lineLimit(1).minimumScaleFactor(0.55)
            Text(r.map { $0.source == "UIKit" || $0.source.hasPrefix("ProcessInfo") ? "Live system status" : ($0.date == nil ? "Imported · time unknown" : "Recorded \($0.date!.formatted(date:.abbreviated,time:.shortened))") } ?? "Not available").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }.frame(maxWidth:.infinity,alignment:.leading).panel()
    }
    var thermalChart: some View {
        let data = store.imported.filter { $0.unit == "°C" && $0.number != nil && $0.date != nil }.sorted { $0.date! < $1.date! }
        return VStack(alignment:.leading,spacing:12) {
            Text("Thermal history").font(.headline)
            if data.isEmpty { VStack(spacing:8) { Image(systemName:"chart.xyaxis.line").font(.largeTitle).foregroundStyle(.secondary); Text("No timestamped temperature data").font(.subheadline); Text("Import a supported diagnostic snapshot to plot actual readings.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }.frame(maxWidth:.infinity,minHeight:140) }
            else { Chart(data) { r in LineMark(x:.value("Time",r.date!),y:.value("Temperature °C",r.number!)).foregroundStyle(by:.value("Sensor",r.name)); PointMark(x:.value("Time",r.date!),y:.value("Temperature °C",r.number!)).foregroundStyle(by:.value("Sensor",r.name)).symbolSize(9) }.frame(height:200).chartYAxisLabel("°C") }
        }.panel()
    }
    var sensorPage: some View { ScrollView { VStack(alignment:.leading,spacing:16) { thermalChart; readingsPanel(store.all.filter{$0.category == "Sensors" || $0.category == "Battery & Power"}) }.padding() } }
    var hardware: some View { List { ForEach(categories,id:\.0) { c in NavigationLink { categoryPage(c.0) } label: { Label(c.0,systemImage:c.1).foregroundStyle(c.2) } } } }
    func categoryPage(_ category:String) -> some View {
        ScrollView { VStack(alignment:.leading,spacing:16) {
            if category == "Parts & Service" { Text("Only explicit imported component records appear here. Missing history does not prove a part is original or genuine.").font(.subheadline).foregroundStyle(.secondary).panel() }
            let rows = store.all.filter { $0.category == category }
            if rows.isEmpty { Text("No supported records available.").foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).panel() } else { readingsPanel(rows) }
        }.padding() }.navigationTitle(category).navigationBarTitleDisplayMode(.inline)
    }
    func readingsPanel(_ readings:[Reading]) -> some View {
        VStack(alignment:.leading,spacing:0) { ForEach(readings) { r in
            VStack(alignment:.leading,spacing:5) {
                HStack(alignment:.top) { Text(r.name).font(.subheadline); Spacer(minLength:12); Text(store.revealIdentifiers ? r.display : r.masked).font(.subheadline.weight(.semibold)).multilineTextAlignment(.trailing).textSelection(.enabled) }
                Text(r.source).font(.caption2).foregroundStyle(.secondary)
                if let date = r.date { Text(date.formatted(date:.abbreviated,time:.standard)).font(.caption2).foregroundStyle(.secondary) }
                if !r.detail.isEmpty { Text(r.detail).font(.caption2).foregroundStyle(.secondary) }
            }.padding(.vertical,9)
            if r.id != readings.last?.id { Divider() }
        } }.panel()
    }
    var logs: some View {
        List {
            Section { Button { importing = true } label: { Label("Import diagnostic files",systemImage:"square.and.arrow.down") }.disabled(store.busy); if store.busy { ProgressView("Parsing files…") } }
            Section("Imported files · this session") {
                if store.files.isEmpty { Text("No files imported").foregroundStyle(.secondary) }
                ForEach(store.files) { f in NavigationLink { ScrollView { VStack(alignment:.leading,spacing:14) { Text(f.note).font(.caption).foregroundStyle(.secondary); readingsPanel(f.readings.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }.prefix(500).map{$0}); if f.readings.count > 500 { Text("Display limited to 500 matching records; full recognized data is included in export.").font(.caption) } }.padding() }.navigationTitle(f.name).navigationBarTitleDisplayMode(.inline).searchable(text:$search,prompt:"Search properties") } label: { VStack(alignment:.leading,spacing:4) { Text(f.name); Text("\(f.readings.count) recognized records").font(.caption).foregroundStyle(.secondary); Text(f.note).font(.caption2).foregroundStyle(.secondary) } } }
                .onDelete { store.files.remove(atOffsets:$0) }
            }
        }
    }
    var settings: some View {
        Form {
            Section("Collection") { Toggle("Refresh live status every 10 seconds",isOn:$store.autoRefresh); Button("Refresh now") { store.refresh() }; Text("Only public system APIs and user-selected files are used. Diagnostic files are held in memory for this session.").font(.caption).foregroundStyle(.secondary) }
            Section("Privacy") { Toggle("Reveal imported identifiers",isOn:$store.revealIdentifiers); Button("Clear imported data",role:.destructive) { store.files.removeAll() }; Text("Reports redact recognized serial numbers. File names and other diagnostic values may still contain personal information; review before sharing.").font(.caption).foregroundStyle(.secondary) }
            Section("Reports") { Button { if let data = store.report() { document = JSONDocument(data:data); exporting = true } } label: { Label("Export JSON report",systemImage:"square.and.arrow.up") } }
            Section("About") { Text("iHardware Pro · 0.1"); Text("Read-only diagnostic viewer. Imported values are not independently verified. No privileged system access.").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
private extension View {
    func panel() -> some View { self.padding(15).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18,style:.continuous)) }
}
