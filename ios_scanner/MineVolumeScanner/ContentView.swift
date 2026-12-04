import SwiftUI
import ARKit
import SceneKit
import UIKit

struct ContentView: View {
    @StateObject private var scanner = ScannerEngine()
    var body: some View {
        TabView {
            ScannerTab(scanner: scanner).tabItem { Label("Сканер", systemImage: "viewfinder") }
            VolumeTab(scanner: scanner).tabItem { Label("Объём", systemImage: "sum") }
        }.preferredColorScheme(.dark)
    }
}

private struct ScannerTab: View {
    @ObservedObject var scanner: ScannerEngine
    var body: some View {
        ZStack(alignment: .bottom) {
            ScannerPreview(session: scanner.session).ignoresSafeArea()
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("MineVolume").font(.largeTitle.bold())
                        Text(scanner.status).font(.caption)
                    }
                    Spacer()
                    Text(scanner.isScanning ? "СКАНИРОВАНИЕ" : "ГОТОВ").font(.caption.bold())
                }
                HStack {
                    Label("\(scanner.pointCount.formatted()) точек", systemImage: "point.3.connected.trianglepath.dotted")
                    Spacer()
                    Label(scanner.elapsedText, systemImage: "timer")
                }
                HStack {
                    Button("Начать") { scanner.start() }.buttonStyle(.borderedProminent).tint(.green).disabled(scanner.isScanning)
                    Button("Пауза") { scanner.pause() }.buttonStyle(.bordered).disabled(!scanner.isScanning)
                    Button("Завершить") { scanner.finishAndPrepareExport() }.buttonStyle(.borderedProminent).disabled(scanner.pointCount < 3 || scanner.isScanning)
                }
                if let url = scanner.exportURL {
                    ShareLink(item: url) { Label("Сохранить PLY", systemImage: "square.and.arrow.up") }.buttonStyle(.borderedProminent)
                }
                Text("Обходите объект медленно по кругу. Избегайте резких поворотов и потери трекинга.")
                    .font(.footnote).multilineTextAlignment(.center)
            }.padding().background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 22)).padding()
        }.onAppear { scanner.checkDeviceSupport() }
        .alert("MineVolume", isPresented: $scanner.showAlert) { Button("OK", role: .cancel) {} } message: { Text(scanner.alertMessage) }
    }
}

private struct VolumeTab: View {
    @ObservedObject var scanner: ScannerEngine
    @State private var points: [SIMD3<Float>] = []
    @State private var contour: [SIMD2<Float>] = []
    @State private var base = ""
    @State private var cell = "0.10"
    @State private var result: VolumeResult?
    @State private var shareItems: [URL] = []
    @State private var share = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Расчёт объёма").font(.largeTitle.bold())
                        Spacer()
                        Button("Обновить") { refresh() }
                    }
                    GroupBox("Облако и контур") {
                        Text("Точек: \(points.count.formatted())")
                        if !points.isEmpty {
                            ContourView(points: points, contour: $contour).frame(height: 280)
                            Text("Касайтесь облака, чтобы поставить вершины контура. Минимум 3 вершины.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Text("Вершин: \(contour.count)")
                                Spacer()
                                Button("Очистить", role: .destructive) { contour=[]; result=nil }
                            }
                        } else {
                            Text("Сначала выполни сканирование и нажми «Обновить».").foregroundStyle(.secondary)
                        }
                    }
                    GroupBox("Параметры") {
                        HStack {
                            Text("Отметка основания Z, м")
                            Spacer()
                            TextField("0.00", text: $base).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 110).textFieldStyle(.roundedBorder)
                        }
                        HStack {
                            Text("Размер ячейки, м")
                            Spacer()
                            TextField("0.10", text: $cell).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 110).textFieldStyle(.roundedBorder)
                        }
                    }
                    Button("Рассчитать на iPhone") { calculate() }
                        .buttonStyle(.borderedProminent).frame(maxWidth: .infinity).disabled(points.count < 3 || contour.count < 3)
                    if let r=result {
                        GroupBox("Результат") {
                            VStack(spacing: 10) {
                                metric("Насыпь",r.fillVolume,"м³")
                                metric("Выемка",r.cutVolume,"м³")
                                metric("Чистый объём",r.netVolume,"м³")
                                metric("Площадь проекции",r.projectedArea,"м²")
                                metric("Площадь поверхности (оценка)",r.surfaceArea,"м²")
                                metric("Максимальная высота",r.maxHeight,"м")
                                metric("Минимальная высота",r.minHeight,"м")
                                Text("Учтено ячеек: \(r.cellCount)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button("Экспорт PDF, CSV, DXF и PLY") {
                            do { shareItems=try ExportManager.makePackage(points:points,boundary:contour,result:r);share=true }
                            catch { self.error=error.localizedDescription }
                        }.buttonStyle(.borderedProminent).frame(maxWidth:.infinity)
                    }
                    Text("Предварительный расчёт по iPhone LiDAR. Локальная система координат, не МСК. Не является аттестованным маркшейдерским измерением. Проверяйте контур, основание и объём независимой съёмкой.")
                        .font(.footnote).foregroundStyle(.orange)
                }.padding()
            }.toolbar(.hidden,for:.navigationBar).onAppear { refresh() }
                .sheet(isPresented:$share) { ShareSheet(items:shareItems) }
                .alert("MineVolume",isPresented:Binding(get:{error != nil},set:{if !$0{error=nil}})) {
                    Button("OK",role:.cancel){error=nil}
                } message: { Text(error ?? "") }
        }
    }
    private func metric(_ title:String,_ value:Double,_ unit:String)->some View {
        HStack { Text(title); Spacer(); Text(String(format:"%.3f %@",value,unit)).monospacedDigit().bold() }
    }
    private func refresh() {
        points=scanner.pointSnapshot()
        if base.isEmpty,let z=points.map({Double($0.z)}).min(){base=String(format:"%.2f",z)}
        result=nil
    }
    private func number(_ s:String)throws->Double {
        guard let v=Double(s.replacingOccurrences(of:",",with:".")),v.isFinite else { throw VolumeError.invalidParameters }
        return v
    }
    private func calculate() {
        do { result=try VolumeCalculator.calculate(points:points,boundary:contour,baseElevation:number(base),cellSize:number(cell)) }
        catch { self.error=error.localizedDescription }
    }
}

private struct ContourView: View {
    let points:[SIMD3<Float>]
    @Binding var contour:[SIMD2<Float>]
    var body:some View {
        GeometryReader { geo in
            let b=Bounds(points:points)
            Canvas { ctx,size in
                ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.color(.black.opacity(0.35)))
                let strideBy=max(1,points.count/8000)
                for i in Swift.stride(from:0,to:points.count,by:strideBy) {
                    let p=points[i],q=b.screen(p.x,p.y,size)
                    ctx.fill(Path(ellipseIn:CGRect(x:q.x-1,y:q.y-1,width:2,height:2)),with:.color(.cyan.opacity(0.5)))
                }
                if !contour.isEmpty {
                    var path=Path()
                    for (i,p) in contour.enumerated() {
                        let q=b.screen(p.x,p.y,size)
                        if i==0 {path.move(to:q)} else {path.addLine(to:q)}
                        ctx.fill(Path(ellipseIn:CGRect(x:q.x-5,y:q.y-5,width:10,height:10)),with:.color(.orange))
                    }
                    if contour.count>2 {path.addLine(to:b.screen(contour[0].x,contour[0].y,size))}
                    ctx.stroke(path,with:.color(.orange),lineWidth:2)
                }
            }.contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { value in
                let p=b.world(value.location,geo.size);contour.append(SIMD2<Float>(p.x,p.y))
            })
        }
    }
}
private struct Bounds {
    let x0:Float,x1:Float,y0:Float,y1:Float
    init(points:[SIMD3<Float>]) {
        x0=points.map(\.x).min() ?? 0;x1=points.map(\.x).max() ?? 1
        y0=points.map(\.y).min() ?? 0;y1=points.map(\.y).max() ?? 1
    }
    func screen(_ x:Float,_ y:Float,_ s:CGSize)->CGPoint {
        CGPoint(x:10+CGFloat((x-x0)/max(x1-x0,0.001))*(s.width-20),
                y:s.height-10-CGFloat((y-y0)/max(y1-y0,0.001))*(s.height-20))
    }
    func world(_ p:CGPoint,_ s:CGSize)->SIMD2<Float> {
        let u=max(0,min(1,(p.x-10)/max(s.width-20,1)))
        let v=max(0,min(1,(s.height-10-p.y)/max(s.height-20,1)))
        return SIMD2<Float>(x0+Float(u)*(x1-x0),y0+Float(v)*(y1-y0))
    }
}
struct ShareSheet:UIViewControllerRepresentable {
    let items:[Any]
    func makeUIViewController(context:Context)->UIActivityViewController { UIActivityViewController(activityItems:items,applicationActivities:nil) }
    func updateUIViewController(_ ui:UIActivityViewController,context:Context) {}
}
struct ScannerPreview:UIViewRepresentable {
    let session:ARSession
    func makeUIView(context:Context)->ARSCNView {
        let v=ARSCNView(frame:.zero);v.session=session;v.scene=SCNScene();v.scene.background.contents=UIColor.black;return v
    }
    func updateUIView(_ ui:UIView,context:Context) {}
}
