import Foundation
import UIKit
import simd

enum ExportManager {
 static func makePackage(points:[SIMD3<Float>],boundary:[SIMD2<Float>],result:VolumeResult)throws->[URL] {
  let dir=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
  let stamp=ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")
  let prefix="MineVolume_\(stamp)"
  let ply=dir.appendingPathComponent(prefix+".ply"),csv=dir.appendingPathComponent(prefix+"_расчёт.csv")
  let dxf=dir.appendingPathComponent(prefix+".dxf"),pdf=dir.appendingPathComponent(prefix+"_отчёт.pdf")
  try writePLY(points,to:ply);try writeCSV(result,to:csv);try writeDXF(points:points,boundary:boundary,to:dxf);try writePDF(result,to:pdf)
  return [pdf,csv,dxf,ply]
 }
 static func writePLY(_ points:[SIMD3<Float>],to url:URL)throws {
  var s="ply\nformat ascii 1.0\ncomment MineVolume local ARKit coordinates in meters\nelement vertex \(points.count)\nproperty float x\nproperty float y\nproperty float z\nend_header\n"
  s.reserveCapacity(points.count*42)
  for p in points{s += String(format:"%.5f %.5f %.5f\n",Double(p.x),Double(p.y),Double(p.z))}
  try s.write(to:url,atomically:true,encoding:.ascii)
 }
 private static func writeCSV(_ r:VolumeResult,to url:URL)throws {
  let rows=["Показатель;Значение;Единица","Отметка основания;\(r.baseElevation);м","Размер ячейки;\(r.cellSize);м","Объём насыпи;\(r.fillVolume);м3","Объём выемки;\(r.cutVolume);м3","Чистый объём;\(r.netVolume);м3","Площадь проекции;\(r.projectedArea);м2","Площадь поверхности;\(r.surfaceArea);м2","Максимальная высота;\(r.maxHeight);м","Минимальная высота;\(r.minHeight);м","Точек;\(r.sourcePointCount);шт","Ячеек;\(r.cellCount);шт"]
  try (rows.joined(separator:"\n")+"\n").write(to:url,atomically:true,encoding:.utf8)
 }
 private static func writeDXF(points:[SIMD3<Float>],boundary:[SIMD2<Float>],to url:URL)throws {
  var s="0\nSECTION\n2\nHEADER\n9\n$INSUNITS\n70\n6\n0\nENDSEC\n0\nSECTION\n2\nENTITIES\n"
  for p in points{s += "0\nPOINT\n8\nMINEVOLUME_POINTS\n10\n\(p.x)\n20\n\(p.y)\n30\n\(p.z)\n"}
  s += "0\nLWPOLYLINE\n8\nMINEVOLUME_BOUNDARY\n90\n\(boundary.count)\n70\n1\n"
  for p in boundary{s += "10\n\(p.x)\n20\n\(p.y)\n"}
  s += "0\nENDSEC\n0\nEOF\n"
  try s.write(to:url,atomically:true,encoding:.ascii)
 }
 private static func writePDF(_ r:VolumeResult,to url:URL)throws {
  let bounds=CGRect(x:0,y:0,width:595,height:842),renderer=UIGraphicsPDFRenderer(bounds:bounds)
  let data=renderer.pdfData{ctx in
   ctx.beginPage()
   "MineVolume — отчёт расчёта объёма".draw(at:CGPoint(x:40,y:45),withAttributes:[.font:UIFont.boldSystemFont(ofSize:20),.foregroundColor:UIColor.black])
   "Предварительный расчёт по облаку iPhone LiDAR. Не является аттестованным измерением.".draw(in:CGRect(x:40,y:82,width:510,height:45),withAttributes:[.font:UIFont.systemFont(ofSize:11),.foregroundColor:UIColor.darkGray])
   let rows=[("Дата",DateFormatter.localizedString(from:Date(),dateStyle:.short,timeStyle:.short)),("Система","Локальная ARKit, метры"),("Основание","\(r.baseElevation) м"),("Ячейка","\(r.cellSize) м"),("Насыпь","\(String(format:"%.3f",r.fillVolume)) м³"),("Выемка","\(String(format:"%.3f",r.cutVolume)) м³"),("Чистый объём","\(String(format:"%.3f",r.netVolume)) м³"),("Площадь проекции","\(String(format:"%.3f",r.projectedArea)) м²"),("Площадь поверхности","\(String(format:"%.3f",r.surfaceArea)) м²"),("Макс. высота","\(String(format:"%.3f",r.maxHeight)) м"),("Мин. высота","\(String(format:"%.3f",r.minHeight)) м"),("Точек","\(r.sourcePointCount)"),("Ячеек","\(r.cellCount)")]
   var y:CGFloat=150
   for (k,v) in rows{k.draw(at:CGPoint(x:42,y:y),withAttributes:[.font:UIFont.systemFont(ofSize:12),.foregroundColor:UIColor.darkGray]);v.draw(at:CGPoint(x:300,y:y),withAttributes:[.font:UIFont.boldSystemFont(ofSize:12),.foregroundColor:UIColor.black]);y += 32}
   "Проверьте контур, основание и полноту сканирования. Для производственного применения сравните результат с независимой тахеометрической или RTK-съёмкой.".draw(in:CGRect(x:42,y:y+20,width:510,height:100),withAttributes:[.font:UIFont.systemFont(ofSize:11),.foregroundColor:UIColor.darkGray])
  };try data.write(to:url,options:.atomic)
 }
}
