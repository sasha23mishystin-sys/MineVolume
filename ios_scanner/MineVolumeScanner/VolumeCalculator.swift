import Foundation
import simd

struct VolumeResult: Codable {
 let baseElevation: Double
 let cellSize: Double
 let fillVolume: Double
 let cutVolume: Double
 let netVolume: Double
 let projectedArea: Double
 let surfaceArea: Double
 let maxHeight: Double
 let minHeight: Double
 let cellCount: Int
 let sourcePointCount: Int
}
enum VolumeError: LocalizedError {
 case notEnoughPoints, invalidContour, invalidParameters
 var errorDescription:String? {
  switch self {
  case .notEnoughPoints: return "Слишком мало точек. Выполните сканирование."
  case .invalidContour: return "Контур некорректен: минимум 3 вершины без самопересечений."
  case .invalidParameters: return "Проверьте отметку основания и размер ячейки."
  }
 }
}
private struct GridKey:Hashable { let x:Int; let y:Int }
private struct Bin { var sum=0.0; var count=0; var mean:Double { sum/Double(max(count,1)) } }

enum VolumeCalculator {
 static func calculate(points:[SIMD3<Float>], boundary:[SIMD2<Float>], baseElevation:Double, cellSize:Double)throws->VolumeResult {
  guard points.count>=3 else { throw VolumeError.notEnoughPoints }
  guard boundary.count>=3,cellSize>=0.025,cellSize<=2,cellSize.isFinite,baseElevation.isFinite else { throw VolumeError.invalidParameters }
  guard abs(area(boundary))>1e-6,!selfIntersects(boundary) else { throw VolumeError.invalidContour }
  let minX=Double(points.map(\.x).min() ?? 0),minY=Double(points.map(\.y).min() ?? 0)
  var bins:[GridKey:Bin]=[:]
  for p in points {
   let x=Double(p.x),y=Double(p.y),z=Double(p.z)
   if !x.isFinite || !y.isFinite || !z.isFinite { continue }
   let key=GridKey(x:Int(floor((x-minX)/cellSize)),y:Int(floor((y-minY)/cellSize)))
   var b=bins[key] ?? Bin();b.sum += z;b.count += 1;bins[key]=b
  }
  let cellArea=cellSize*cellSize
  var fill=0.0,cut=0.0,projected=0.0,surface=0.0
  var maxH = -Double.greatestFiniteMagnitude,minH = Double.greatestFiniteMagnitude
  var valid:[GridKey:Double]=[:]
  for (key,b) in bins {
   let x=minX+(Double(key.x)+0.5)*cellSize,y=minY+(Double(key.y)+0.5)*cellSize
   if inside(SIMD2<Double>(x,y),polygon:boundary) {
    valid[key]=b.mean;let h=b.mean-baseElevation
    if h>=0 {fill += h*cellArea} else {cut += -h*cellArea}
    projected += cellArea;maxH=max(maxH,h);minH=min(minH,h)
   }
  }
  guard !valid.isEmpty else {throw VolumeError.invalidContour}
  for (key,z) in valid {
   let l=valid[GridKey(x:key.x-1,y:key.y)] ?? z,r=valid[GridKey(x:key.x+1,y:key.y)] ?? z
   let d=valid[GridKey(x:key.x,y:key.y-1)] ?? z,u=valid[GridKey(x:key.x,y:key.y+1)] ?? z
   surface += cellArea*sqrt(1+pow((r-l)/(2*cellSize),2)+pow((u-d)/(2*cellSize),2))
  }
  return VolumeResult(baseElevation:baseElevation,cellSize:cellSize,fillVolume:fill,cutVolume:cut,netVolume:fill-cut,projectedArea:projected,surfaceArea:surface,maxHeight:maxH,minHeight:minH,cellCount:valid.count,sourcePointCount:points.count)
 }
 private static func inside(_ p:SIMD2<Double>,polygon:[SIMD2<Float>])->Bool {
  var inside=false;var j=polygon.count-1
  for i in polygon.indices {
   let xi=Double(polygon[i].x),yi=Double(polygon[i].y),xj=Double(polygon[j].x),yj=Double(polygon[j].y)
   if (yi>p.y) != (yj>p.y),p.x < (xj-xi)*(p.y-yi)/(yj-yi+1e-30)+xi {inside.toggle()}
   j=i
  };return inside
 }
 private static func area(_ p:[SIMD2<Float>])->Double {
  var a=0.0;for i in p.indices {let j=(i+1)%p.count;a += Double(p[i].x)*Double(p[j].y)-Double(p[j].x)*Double(p[i].y)};return a/2
 }
 private static func selfIntersects(_ p:[SIMD2<Float>])->Bool {
  if p.count<4{return false}
  func o(_ a:SIMD2<Float>,_ b:SIMD2<Float>,_ c:SIMD2<Float>)->Float {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
  for i in p.indices {let i2=(i+1)%p.count
   for j in (i+1)..<p.count {let j2=(j+1)%p.count
    if i==j || i2==j || j2==i {continue}
    if o(p[i],p[i2],p[j])*o(p[i],p[i2],p[j2])<0 && o(p[j],p[j2],p[i])*o(p[j],p[j2],p[i2])<0{return true}
   }
  };return false
 }
}
