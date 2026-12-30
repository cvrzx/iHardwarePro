import Foundation
import SQLite3

/// Consumes only files explicitly selected by the user. No privileged access.
enum DiagnosticImporter {
    static let limit = 12_000
    static let byteLimit = 100 * 1024 * 1024
    struct Field { let name: String; let category: String; let unit: String; let sensitive: Bool }
    static let fields: [String: Field] = {
        var m: [String: Field] = [:]
        func register(_ keys: [String], _ name: String, _ category: String, _ unit: String = "", sensitive: Bool = false) {
            for k in keys { m[normalize(k)] = Field(name: name, category: category, unit: unit, sensitive: sensitive) }
        }
        register(["productType","modelIdentifier","hw.machine"], "Model identifier", "Device")
        register(["serialNumber","deviceSerialNumber"], "Serial number", "Device", sensitive: true)
        register(["chipset","socName","chipName"], "Chipset", "Device")
        register(["boardConfig","boardConfiguration"], "Board configuration", "Device")
        register(["hardwareModel"], "Hardware model", "Device")
        register(["batteryCycleCount","cycleCount","last_value_CycleCount"], "Battery cycle count", "Battery & Power", "cycles")
        register(["batteryHealthPercent","maximumCapacityPercent","last_value_MaximumCapacityPercent"], "Maximum capacity", "Battery & Power", "%")
        register(["designCapacitymAh"], "Design capacity", "Battery & Power", "mAh")
        register(["nominalChargeCapacitymAh","actualCapacitymAh"], "Actual capacity", "Battery & Power", "mAh")
        register(["batteryTemperatureC","batteryTemperatureCelsius"], "Battery temperature", "Sensors", "°C")
        register(["cpuTemperatureC","cpuTemperatureCelsius"], "CPU temperature", "Sensors", "°C")
        register(["gpuTemperatureC","gpuTemperatureCelsius"], "GPU temperature", "Sensors", "°C")
        register(["skinTemperatureC"], "Skin temperature", "Sensors", "°C")
        register(["displayTemperatureC"], "Display temperature", "Sensors", "°C")
        register(["batteryVoltageV"], "Battery voltage", "Battery & Power", "V")
        register(["batteryCurrentmA"], "Battery current", "Battery & Power", "mA")
        register(["chargingPowerW","chargingWattage"], "Charging power", "Battery & Power", "W")
        register(["batteryFirstUseDate"], "Battery first use", "Parts & Service")
        register(["batteryManufactureDate"], "Battery manufacture date", "Parts & Service")
        register(["displayManufacturer","panelManufacturer"], "Display manufacturer", "Display & Touch")
        register(["ramManufacturer","memoryManufacturer"], "RAM manufacturer", "Processor & Memory")
        register(["nandManufacturer","storageManufacturer"], "Storage manufacturer", "Storage")
        for part in ["battery","display","rearCamera","frontCamera","trueDepth","logicBoard"] {
            let label = ["rearCamera":"Rear camera","frontCamera":"Front camera","trueDepth":"TrueDepth","logicBoard":"Logic board"][part] ?? part.capitalized
            for (suffix, name) in [("FirstUseDate","first use"),("ManufactureDate","manufacture date"),("ReplacementDate","replacement date"),("ServiceDate","service date"),("VerificationStatus","verification status"),("CalibrationStatus","calibration status"),("PartStatus","part status"),("Manufacturer","manufacturer"),("SerialNumber","serial number")] {
                let key = normalize(part + suffix)
                if m[key] == nil { register([key], "\(label) \(name)", "Parts & Service", sensitive: suffix == "SerialNumber") }
            }
        }
        return m
    }()
    static func normalize(_ key: String) -> String { key.lowercased().filter { $0.isLetter || $0.isNumber } }
    static func timestamp(_ value: Any?) -> Date? {
        guard let value = value as? String else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return f.date(from:value) ?? ISO8601DateFormatter().date(from:value)
    }
    static func property(_ key: String, value: Any, source: String, date: Date?) -> Reading? {
        let k = normalize(key)
        guard let field = fields[k] else { return nil }
        let s: String
        if let v = value as? String { s = v }
        else if let v = value as? NSNumber { s = v.stringValue }
        else { return nil }
        guard !s.isEmpty, s.count <= 400 else { return nil }
        let n = Double(s).flatMap { $0.isFinite ? $0 : nil }
        // Do not interpret undocumented units. Only explicit unit-bearing keys are mapped.
        if !field.unit.isEmpty && n == nil { return nil }
        return Reading(name:field.name,value:s,unit:field.unit,category:field.category,source:source,date:date,number:field.unit.isEmpty ? nil : n,sensitive:field.sensitive,detail:"Imported key: \(key); not independently verified")
    }
    static func walk(_ object: Any, source: String, date: Date? = nil, depth: Int = 0, into out: inout [Reading]) {
        guard depth < 40, out.count < limit else { return }
        if let dict = object as? [String:Any] {
            let time = timestamp(dict["timestamp"] ?? dict["date"]) ?? date
            for (key, val) in dict.sorted(by: {$0.key < $1.key}) {
                if let r = property(key,value:val,source:source,date:time) { out.append(r) }
                if val is [String:Any] || val is [Any] { walk(val,source:source,date:time,depth:depth+1,into:&out) }
                if out.count >= limit { break }
            }
        } else if let arr = object as? [Any] {
            for val in arr { walk(val,source:source,date:date,depth:depth+1,into:&out); if out.count >= limit { break } }
        }
    }
    static func load(_ url: URL) throws -> ImportedFile {
        let scope = url.startAccessingSecurityScopedResource(); defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= byteLimit else { throw ImportError.message("Select a regular file no larger than 100 MB.") }
        let data = try Data(contentsOf:url,options:.mappedIfSafe)
        var out: [Reading] = []
        let name = url.lastPathComponent
        var note = "Recognized fields only; imported readings are not live."
        if data.starts(with: Data("SQLite format 3\0".utf8)) {
            try sqlite(url, source:name, into:&out)
            note += " SQLite snapshot: WAL changes are not included; up to 500 rows per table."
        } else if let json = try? JSONSerialization.jsonObject(with:data) {
            walk(json,source:name,into:&out)
        } else if let plist = try? PropertyListSerialization.propertyList(from:data,options:[],format:nil) {
            walk(plist,source:name,into:&out)
        } else if let text = String(data:data,encoding:.utf8) {
            // Analytics IPS can contain multiple JSON objects on separate lines.
            for line in text.split(whereSeparator: \.isNewline).prefix(100_000) {
                if let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) { walk(obj,source:name,into:&out) }
                else if let equal = line.firstIndex(of:"=") {
                    let key = line[..<equal].trimmingCharacters(in:.whitespacesAndNewlines).trimmingCharacters(in:CharacterSet(charactersIn:"\""))
                    let value = line[line.index(after:equal)...].trimmingCharacters(in:.whitespacesAndNewlines).trimmingCharacters(in:CharacterSet(charactersIn:"\""))
                    if let r = property(key,value:value,source:name,date:nil) { out.append(r) }
                }
                if out.count >= limit { break }
            }
        } else { throw ImportError.message("Unsupported file. Select an extracted JSON, plist, IPS, text or SQLite diagnostic snapshot.") }
        if out.isEmpty { note += " No recognized properties were found. The schema may require a dedicated parser." }
        if out.count >= limit { note += " Reading limit reached." }
        return ImportedFile(name:name,readings:Array(out.prefix(limit)),note:note)
    }
    static func sqlite(_ url: URL, source: String, into out: inout [Reading]) throws {
        var db: OpaquePointer?
        let uri = url.absoluteString + "?immutable=1"
        let rc = sqlite3_open_v2(uri,&db,SQLITE_OPEN_READONLY | SQLITE_OPEN_URI,nil)
        defer { if let db = db { sqlite3_close(db) } }
        guard rc == SQLITE_OK, let db = db else { throw ImportError.message("Could not open the SQLite snapshot read-only.") }
        func query(_ sql: String, row: (OpaquePointer) -> Bool) {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK, let stmt = stmt else { return }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW { if !row(stmt) { break } }
        }
        func string(_ stmt: OpaquePointer, _ column: Int32) -> String? { sqlite3_column_text(stmt,column).map { String(cString:$0) } }
        func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of:"\"",with:"\"\"") + "\"" }
        sqlite3_exec(db,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil)
        var tables: [String] = []
        query("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND upper(sql) NOT LIKE '%VIRTUAL TABLE%' LIMIT 200") { stmt in
            if let s = string(stmt,0) { tables.append(s) }; return true
        }
        for table in tables {
            var columns: [String] = []
            query("PRAGMA table_info(\(quote(table)))") { stmt in if let s = string(stmt,1) { columns.append(s) }; return true }
            let selected = columns.filter { fields[normalize($0)] != nil || ["timestamp","date"].contains($0.lowercased()) }
            guard selected.contains(where:{ fields[normalize($0)] != nil }) else { continue }
            query("SELECT \(selected.map(quote).joined(separator:",")) FROM \(quote(table)) LIMIT 500") { stmt in
                var date: Date?
                for (i,k) in selected.enumerated() where ["timestamp","date"].contains(k.lowercased()) { date = timestamp(string(stmt,Int32(i))) ?? date }
                for (i,k) in selected.enumerated() {
                    if sqlite3_column_type(stmt,Int32(i)) != SQLITE_NULL, let val = string(stmt,Int32(i)), let r = property(k,value:val,source:"\(source) / \(table)",date:date) { out.append(r) }
                    if out.count >= limit { return false }
                }
                return true
            }
            if out.count >= limit { break }
        }
    }
    enum ImportError: LocalizedError { case message(String); var errorDescription: String? { if case let .message(s) = self { return s }; return nil } }
}
