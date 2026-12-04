import SwiftUI
import ARKit
import SceneKit
import UIKit

struct ContentView: View {
    @StateObject private var scanner = ScannerEngine()
    var body: some View {
        ZStack(alignment: .bottom) {
            ScannerPreview(session: scanner.session).ignoresSafeArea()
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MineVolume").font(.title2.bold())
                        Text(scanner.status).font(.caption).foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer()
                    Text(scanner.isScanning ? "СКАНИРОВАНИЕ" : "ГОТОВ")
                        .font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 7)
                        .background(scanner.isScanning ? .green.opacity(0.85) : .gray.opacity(0.7)).clipShape(Capsule())
                }
                HStack(spacing: 12) {
                    Label("\(scanner.pointCount.formatted()) точек", systemImage: "point.3.connected.trianglepath.dotted")
                    Spacer()
                    Label(scanner.elapsedText, systemImage: "timer")
                }.font(.subheadline.monospacedDigit())
                HStack(spacing: 12) {
                    Button { scanner.start() } label: {
                        Label("Начать", systemImage: "record.circle").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(.green).disabled(scanner.isScanning)
                    Button { scanner.pause() } label: {
                        Label("Пауза", systemImage: "pause.circle").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).disabled(!scanner.isScanning)
                    Button { scanner.finishAndPrepareExport() } label: {
                        Label("Завершить", systemImage: "checkmark.circle").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(.blue).disabled(scanner.pointCount < 3 || scanner.isScanning)
                }
                if let url = scanner.exportURL {
                    ShareLink(item: url) {
                        Label("Передать облако точек (.PLY)", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                }
                Text("Обходите объект медленно, избегайте резких поворотов. Результат — локальная модель, не координатная маркшейдерская съёмка.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.78)).multilineTextAlignment(.center)
            }.padding().background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 22)).padding()
        }.preferredColorScheme(.dark)
            .onAppear { scanner.checkDeviceSupport() }
            .alert("MineVolume Scanner", isPresented: $scanner.showAlert) {
                Button("OK", role: .cancel) {}
            } message: { Text(scanner.alertMessage) }
    }
}

struct ScannerPreview: UIViewRepresentable {
    let session: ARSession
    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.session = session
        view.automaticallyUpdatesLighting = false
        view.scene = SCNScene()
        view.scene.background.contents = UIColor.black
        return view
    }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
