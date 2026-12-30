import Foundation
import UIKit
import AVFoundation
import LocalAuthentication
import CoreMotion
import Metal
import ARKit
import Darwin

@MainActor enum DeviceProbe {
    static func collect() -> [Reading] {
        let d = UIDevice.current
        d.isBatteryMonitoringEnabled = true
        let p = ProcessInfo.processInfo
        let screen = UIScreen.main
        var info = utsname(); uname(&info)
        func string<T>(_ field: T) -> String { withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
        let model = string(info.machine)
        var a: [Reading] = []
        func add(_ n: String, _ v: String, _ c: String, _ s: String, _ u: String = "", _ number: Double? = nil) {
            a.append(.live(n, v, c, source: s, unit: u, number: number))
        }
        add("Model identifier", model, "Device", "uname")
        add("System", "\(d.systemName) \(d.systemVersion)", "Device", "UIKit")
        add("OS version / build", p.operatingSystemVersionString, "Device", "ProcessInfo")
        add("Kernel release", string(info.release), "Device", "uname")
        add("CPU cores", String(p.processorCount), "Processor & Memory", "ProcessInfo")
        add("Active CPU cores", String(p.activeProcessorCount), "Processor & Memory", "ProcessInfo")
        add("Physical memory", ByteCountFormatter.string(fromByteCount: Int64(p.physicalMemory), countStyle: .memory), "Processor & Memory", "ProcessInfo")
        if let gpu = MTLCreateSystemDefaultDevice() { add("GPU reported name", gpu.name, "Processor & Memory", "Metal") }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()) {
            for (key, label) in [(FileAttributeKey.systemSize,"Filesystem capacity"),(.systemFreeSize,"Filesystem free space")] {
                if let n = attrs[key] as? NSNumber { add(label, ByteCountFormatter.string(fromByteCount: n.int64Value, countStyle: .file), "Storage", "FileManager") }
            }
        }
        if d.batteryLevel >= 0 {
            let level = Double(d.batteryLevel) * 100
            add("Battery level", String(format:"%.0f",level), "Battery & Power", "UIKit", "%", level)
        }
        let batteryState: String
        switch d.batteryState { case .charging: batteryState = "Charging"; case .full: batteryState = "Full"; case .unplugged: batteryState = "Unplugged"; default: batteryState = "Unavailable" }
        add("Charging state", batteryState, "Battery & Power", "UIKit")
        add("Low Power Mode", p.isLowPowerModeEnabled ? "On" : "Off", "Battery & Power", "ProcessInfo")
        let thermal: String
        switch p.thermalState { case .nominal: thermal = "Nominal"; case .fair: thermal = "Fair"; case .serious: thermal = "Serious"; case .critical: thermal = "Critical"; @unknown default: thermal = "Unknown" }
        add("Thermal state", thermal, "Sensors", "ProcessInfo (not a temperature)")
        add("Native resolution", "\(Int(screen.nativeBounds.width)) × \(Int(screen.nativeBounds.height))", "Display & Touch", "UIKit", "px")
        add("Maximum refresh rate", String(screen.maximumFramesPerSecond), "Display & Touch", "UIKit", "Hz")
        add("Brightness setting", String(format:"%.0f",screen.brightness*100), "Display & Touch", "UIKit", "%")
        add("Native scale", String(format:"%.2f",screen.nativeScale), "Display & Touch", "UIKit")
        let context = LAContext(); var error: NSError?
        let biometrics = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let type: String
        switch context.biometryType { case .faceID: type = "Face ID"; case .touchID: type = "Touch ID"; case .none: type = "None reported"; @unknown default: type = "Other" }
        add("Biometric type", type, "Face ID & TrueDepth", "LocalAuthentication")
        add("Biometrics available now", biometrics ? "Yes" : "No", "Face ID & TrueDepth", "LocalAuthentication")
        if let error = error { add("Biometric status", error.localizedDescription, "Face ID & TrueDepth", "LocalAuthentication") }
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera,.builtInUltraWideCamera,.builtInTelephotoCamera,.builtInTrueDepthCamera]
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        for camera in cameras {
            let position = camera.position == .front ? "Front" : camera.position == .back ? "Rear" : "Other"
            let category = camera.deviceType == .builtInTrueDepthCamera ? "Face ID & TrueDepth" : "Cameras"
            let name = "\(position) \(camera.localizedName)"
            add(name, "Detected", category, "AVFoundation")
            let dims = camera.formats.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
            if let maxDim = dims.max(by: { Int64($0.width)*Int64($0.height) < Int64($1.width)*Int64($1.height) }) {
                add("\(name) maximum video format", "\(maxDim.width) × \(maxDim.height)", category, "AVFoundation", "px")
            }
            if let fps = camera.formats.flatMap({ $0.videoSupportedFrameRateRanges }).map({ $0.maxFrameRate }).max() { add("\(name) maximum frame rate", String(format:"%.0f",fps), category, "AVFoundation", "fps") }
            add("\(name) focus support", camera.isFocusModeSupported(.autoFocus) ? "Yes" : "No", category, "AVFoundation")
        }
        let motion = CMMotionManager()
        for (name, status) in [("Accelerometer", motion.isAccelerometerAvailable),("Gyroscope",motion.isGyroAvailable),("Magnetometer",motion.isMagnetometerAvailable),("Barometer",CMAltimeter.isRelativeAltitudeAvailable()),("Scene depth support",ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth))] {
            add(name, status ? "Supported" : "Not reported", "Sensors", "CoreMotion / ARKit")
        }
        return a
    }
}
