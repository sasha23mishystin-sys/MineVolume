import Foundation
import ARKit
import AVFoundation
import Combine
import CoreVideo
import simd

final class ScannerEngine: NSObject, ObservableObject, ARSessionDelegate {
    let session = ARSession()
    private let frameQueue = DispatchQueue(label: "com.minevolume.scanner.frames", qos: .userInitiated)

    @Published private(set) var status = "Готов к сканированию"
    @Published private(set) var isScanning = false
    @Published private(set) var pointCount = 0
    @Published private(set) var elapsedText = "00:00"
    @Published var exportURL: URL?
    @Published var showAlert = false
    @Published var alertMessage = ""

    private let lock = NSLock()
    private var captureEnabled = false
    private var points: [SIMD3<Float>] = []
    private var origin: SIMD3<Float>?
    private var frameCounter = 0
    private var lastTrackingIsNormal: Bool?
    private var sessionStarted = false
    private var startedAt: Date?
    private var totalElapsed: TimeInterval = 0
    private let frameStride = 3
    private let pixelStride = 4
    private let maximumPoints = 900_000

    override init() {
        super.init()
        session.delegateQueue = frameQueue
        session.delegate = self
    }

    func pointSnapshot() -> [SIMD3<Float>] {
        lock.lock()
        defer { lock.unlock() }
        return points
    }

    func checkDeviceSupport() {
        guard ARWorldTrackingConfiguration.isSupported else {
            alert("Устройство не поддерживает ARWorldTracking.")
            return
        }
        let config = ARWorldTrackingConfiguration()
        guard config.supportsFrameSemantics(.sceneDepth) else {
            alert("LiDAR sceneDepth недоступен. Требуется iPhone/iPad с LiDAR.")
            return
        }
        status = "LiDAR доступен"
    }

    func start() {
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .denied || auth == .restricted {
            alert("Нет доступа к камере. Разрешите камеру в настройках iPhone.")
            return
        }
        if auth == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted { self.runSession() }
                    else { self.alert("Доступ к камере не предоставлен.") }
                }
            }
        } else {
            runSession()
        }
    }

    private func runSession() {
        if !sessionStarted && exportURL != nil {
            lock.lock()
            points.removeAll(keepingCapacity: true)
            origin = nil
            lock.unlock()
            pointCount = 0
            exportURL = nil
            totalElapsed = 0
            frameCounter = 0
        }

        let config = ARWorldTrackingConfiguration()
        guard config.supportsFrameSemantics(.sceneDepth) else {
            alert("На этом устройстве нет поддержки LiDAR sceneDepth.")
            return
        }
        config.frameSemantics.insert(.sceneDepth)
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        config.worldAlignment = .gravity
        config.environmentTexturing = .none

        lock.lock()
        if points.isEmpty { origin = nil }
        let isFirstScan = points.isEmpty
        lock.unlock()
        let options: ARSession.RunOptions = isFirstScan ? [.resetTracking, .removeExistingAnchors] : []
        if !sessionStarted {
            session.run(config, options: options)
            sessionStarted = true
        }
        lock.lock()
        captureEnabled = true
        lock.unlock()
        startedAt = Date()
        isScanning = true
        status = "Идёт запись LiDAR"
    }

    func pause() {
        guard isScanning else { return }
        lock.lock()
        captureEnabled = false
        lock.unlock()
        if let startedAt { totalElapsed += Date().timeIntervalSince(startedAt) }
        startedAt = nil
        isScanning = false
        status = "Пауза"
        updateElapsed()
    }

    func finishAndPrepareExport() {
        lock.lock()
        captureEnabled = false
        lock.unlock()
        if isScanning {
            if let startedAt { totalElapsed += Date().timeIntervalSince(startedAt) }
            startedAt = nil
            isScanning = false
        }
        if sessionStarted {
            session.pause()
            sessionStarted = false
        }
        frameQueue.sync {}
        lock.lock()
        let snapshot = points
        lock.unlock()
        guard snapshot.count >= 3 else {
            alert("Недостаточно точек. Выполните сканирование объекта.")
            return
        }
        do {
            let url = try writePLY(points: snapshot)
            exportURL = url
            status = "Сканирование сохранено"
            updateElapsed()
        } catch {
            alert("Не удалось сохранить PLY: \(error.localizedDescription)")
        }
    }

    private func writePLY(points: [SIMD3<Float>]) throws -> URL {
        let fm = FileManager.default
        let folder = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = folder.appendingPathComponent("MineVolume_\(stamp).ply")
        var text = "ply\nformat ascii 1.0\ncomment MineVolume local ARKit coordinates in meters\nelement vertex \(points.count)\nproperty float x\nproperty float y\nproperty float z\nend_header\n"
        text.reserveCapacity(points.count * 42)
        let posix = Locale(identifier: "en_US_POSIX")
        for p in points {
            text += String(format: "%.5f %.5f %.5f\n", locale: posix, p.x, p.y, p.z)
        }
        try text.write(to: url, atomically: true, encoding: .ascii)
        return url
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        lock.lock()
        let shouldCapture = captureEnabled
        lock.unlock()
        guard shouldCapture else { return }
        let trackingIsNormal: Bool
        if case .normal = frame.camera.trackingState { trackingIsNormal = true }
        else { trackingIsNormal = false }
        if lastTrackingIsNormal != trackingIsNormal {
            lastTrackingIsNormal = trackingIsNormal
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isScanning else { return }
                self.status = trackingIsNormal
                    ? "Идёт запись LiDAR"
                    : "Трекинг нестабилен — двигайтесь медленнее и добавьте ориентиры"
            }
        }
        guard trackingIsNormal, let depth = frame.sceneDepth else { return }
        frameCounter += 1
        if frameCounter % frameStride != 0 { return }
        process(depth: depth, frame: frame)
    }

    private func process(depth: ARDepthData, frame: ARFrame) {
        let depthBuffer = depth.depthMap
        CVPixelBufferLockBaseAddress(depthBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(depthBuffer)
        let height = CVPixelBufferGetHeight(depthBuffer)
        guard let base = CVPixelBufferGetBaseAddress(depthBuffer) else { return }
        let rowBytes = CVPixelBufferGetBytesPerRow(depthBuffer)
        let depthFormat = CVPixelBufferGetPixelFormatType(depthBuffer)
        guard depthFormat == kCVPixelFormatType_DepthFloat32 ||
              depthFormat == kCVPixelFormatType_OneComponent32Float else { return }

        var confidenceBase: UnsafeMutableRawPointer?
        var confidenceRowBytes = 0
        if let confidence = depth.confidenceMap {
            CVPixelBufferLockBaseAddress(confidence, .readOnly)
            confidenceBase = CVPixelBufferGetBaseAddress(confidence)
            confidenceRowBytes = CVPixelBufferGetBytesPerRow(confidence)
        }
        defer {
            if depth.confidenceMap != nil {
                CVPixelBufferUnlockBaseAddress(depth.confidenceMap!, .readOnly)
            }
        }

        let intrinsics = frame.camera.intrinsics
        let imageSize = frame.camera.imageResolution
        let sx = Float(width) / Float(imageSize.width)
        let sy = Float(height) / Float(imageSize.height)
        let fx = intrinsics.columns.0.x * sx
        let fy = intrinsics.columns.1.y * sy
        let cx = intrinsics.columns.2.x * sx
        let cy = intrinsics.columns.2.y * sy
        guard fx > 0, fy > 0 else { return }

        let cameraTransform = frame.camera.transform
        let cameraPosition = SIMD3<Float>(cameraTransform.columns.3.x,
                                          cameraTransform.columns.3.y,
                                          cameraTransform.columns.3.z)
        lock.lock()
        if origin == nil { origin = cameraPosition }
        let scanOrigin = origin ?? cameraPosition
        let currentCount = points.count
        lock.unlock()
        if currentCount >= maximumPoints { return }

        var batch: [SIMD3<Float>] = []
        batch.reserveCapacity((width / pixelStride) * (height / pixelStride) / 2)
        for v in stride(from: 0, to: height, by: pixelStride) {
            let row = base.advanced(by: v * rowBytes).assumingMemoryBound(to: Float32.self)
            let confidenceRow: UnsafeMutablePointer<UInt8>? = confidenceBase.map {
                $0.advanced(by: v * confidenceRowBytes).assumingMemoryBound(to: UInt8.self)
            }
            for u in stride(from: 0, to: width, by: pixelStride) {
                if let confidenceRow, confidenceRow[u] < 1 { continue }
                let d = row[u]
                if !d.isFinite || d < 0.25 || d > 8.0 { continue }
                let cameraPoint = SIMD4<Float>(
                    (Float(u) - cx) * d / fx,
                    -(Float(v) - cy) * d / fy,
                    -d,
                    1.0
                )
                let world4 = cameraTransform * cameraPoint
                let world = SIMD3<Float>(world4.x, world4.y, world4.z)
                let local = SIMD3<Float>(
                    world.x - scanOrigin.x,
                    -(world.z - scanOrigin.z),
                    world.y - scanOrigin.y
                )
                batch.append(local)
                if currentCount + batch.count >= maximumPoints { break }
            }
            if currentCount + batch.count >= maximumPoints { break }
        }

        lock.lock()
        points.append(contentsOf: batch)
        let count = points.count
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.pointCount = count
            self?.updateElapsed()
        }
    }

    private func updateElapsed() {
        var elapsed = totalElapsed
        if let startedAt { elapsed += Date().timeIntervalSince(startedAt) }
        let seconds = Int(elapsed)
        elapsedText = String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func alert(_ message: String) {
        alertMessage = message
        showAlert = true
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        lock.lock()
        captureEnabled = false
        points.removeAll(keepingCapacity: false)
        origin = nil
        lock.unlock()
        DispatchQueue.main.async {
            self.isScanning = false
            self.sessionStarted = false
            self.pointCount = 0
            self.exportURL = nil
            self.status = "Ошибка ARKit — начните новый скан"
            self.alert(error.localizedDescription)
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        lock.lock()
        captureEnabled = false
        points.removeAll(keepingCapacity: false)
        origin = nil
        lock.unlock()
        DispatchQueue.main.async {
            self.isScanning = false
            self.sessionStarted = false
            self.pointCount = 0
            self.exportURL = nil
            self.status = "Сканирование прервано — начните заново"
            self.alert("Сеанс камеры был прерван. Предыдущий частичный скан удалён, чтобы не объединять координаты разных сеансов ARKit.")
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async {
            self.status = "Камера снова доступна. Нажмите Начать для нового скана."
        }
    }
}
