from __future__ import annotations
from io import BytesIO, StringIO
import json, csv
import numpy as np

def json_bytes(data:dict)->bytes:
    return json.dumps(data,ensure_ascii=False,indent=2).encode("utf-8")

def csv_bytes(data:dict)->bytes:
    out=StringIO(); w=csv.writer(out); w.writerow(["Показатель","Значение"])
    for k,v in data.items(): w.writerow([k,v])
    return out.getvalue().encode("utf-8-sig")

def tin_obj_bytes(surface)->bytes:
    from core.mesh import clipped_tin_mesh
    vertices,faces=clipped_tin_mesh(surface); lines=["# MineVolume clipped TIN mesh"]
    lines += [f"v {x:.6f} {y:.6f} {z:.6f}" for x,y,z in vertices]
    lines += [f"f {a+1} {b+1} {c+1}" for a,b,c in faces]
    return ("\n".join(lines)+"\n").encode()

def tin_ply_bytes(surface)->bytes:
    from core.mesh import clipped_tin_mesh
    v,f=clipped_tin_mesh(surface)
    lines=["ply","format ascii 1.0",f"element vertex {len(v)}","property double x","property double y","property double z",f"element face {len(f)}","property list uchar int vertex_indices","end_header"]
    lines += [f"{x:.6f} {y:.6f} {z:.6f}" for x,y,z in v]
    lines += [f"3 {a} {b} {c}" for a,b,c in f]
    return ("\n".join(lines)+"\n").encode("ascii")

def tin_dxf_bytes(surface)->bytes:
    import ezdxf
    from core.mesh import clipped_tin_mesh
    v,f=clipped_tin_mesh(surface); doc=ezdxf.new("R2013"); msp=doc.modelspace()
    for a,b,c in f:
        p=[tuple(map(float,v[i])) for i in (a,b,c)]
        msp.add_3dface([p[0],p[1],p[2],p[2]],dxfattribs={"layer":"MINEVOLUME_TIN"})
    msp.add_lwpolyline(list(surface.boundary.exterior.coords)[:-1],close=True,dxfattribs={"layer":"MINEVOLUME_BOUNDARY"})
    stream=StringIO(); doc.write(stream); return stream.getvalue().encode()

def pdf_report_bytes(result:dict,source_name:str,point_count:int,boundary_source:str)->bytes:
    from reportlab.lib.pagesizes import A4
    from reportlab.lib import colors
    from reportlab.lib.styles import getSampleStyleSheet,ParagraphStyle
    from reportlab.lib.units import mm
    from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Table,TableStyle
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.pdfbase import pdfmetrics
    from xml.sax.saxutils import escape
    from datetime import datetime
    import os
    bio=BytesIO(); styles=getSampleStyleSheet(); font="Helvetica"; bold="Helvetica-Bold"
    for path,bpath in [(r"C:\\Windows\\Fonts\\arial.ttf",r"C:\\Windows\\Fonts\\arialbd.ttf"),("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf","/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")]:
        if os.path.exists(path):
            try:
                pdfmetrics.registerFont(TTFont("MVUnicode",path)); font="MVUnicode"
                if os.path.exists(bpath): pdfmetrics.registerFont(TTFont("MVUnicodeBold",bpath)); bold="MVUnicodeBold"
                break
            except Exception: pass
    styles["Normal"].fontName=font; styles["Title"].fontName=bold
    styles.add(ParagraphStyle(name="SmallMV",parent=styles["BodyText"],fontName=font,fontSize=8,leading=11))
    story=[Paragraph("MineVolume — отчёт расчёта объёма",styles["Title"]),
      Paragraph("Предварительный инженерный расчёт. Не является подтверждением точности измерений.",styles["SmallMV"]),
      Spacer(1,6*mm),Paragraph(f"<b>Объект:</b> {escape(str(result.get('project_name','Без названия')))}",styles["Normal"]),
      Paragraph(f"<b>Дата:</b> {datetime.now().astimezone().strftime('%d.%m.%Y %H:%M %Z')}",styles["Normal"]),
      Paragraph(f"<b>Файл:</b> {escape(source_name)}",styles["Normal"]),
      Paragraph(f"<b>Точек:</b> {point_count}",styles["Normal"]),
      Paragraph(f"<b>Граница:</b> {escape(boundary_source)}",styles["Normal"]),Spacer(1,5*mm)]
    labels={"calculation_method":"Метод","base_z_m":"Отметка основания, м","volume_fill_m3":"Объём насыпи, м³","volume_cut_m3":"Объём выемки, м³","net_volume_m3":"Чистый объём, м³","projected_area_m2":"Площадь проекции, м²","surface_area_m2":"Площадь поверхности, м²","max_height_above_base_m":"Максимальная высота, м","grid_step_m":"Шаг сетки, м","triangle_count":"Треугольников","boundary_area_m2":"Площадь контура, м²"}
    rows=[["Показатель","Значение"]]
    for k,label in labels.items():
        if k in result: rows.append([label,str(result[k])])
    table=Table(rows,colWidths=[90*mm,80*mm],repeatRows=1)
    table.setStyle(TableStyle([("BACKGROUND",(0,0),(-1,0),colors.HexColor("#24364B")),("TEXTCOLOR",(0,0),(-1,0),colors.white),("GRID",(0,0),(-1,-1),.4,colors.grey),("FONTNAME",(0,0),(-1,-1),font),("FONTSIZE",(0,0),(-1,-1),9),("PADDING",(0,0),(-1,-1),6)]))
    story += [table,Spacer(1,5*mm),Paragraph("Проверьте систему координат, единицы, контур и основание. Для производственного применения сопоставьте результат с независимой тахеометрической или RTK-съёмкой.",styles["SmallMV"])]
    SimpleDocTemplate(bio,pagesize=A4,rightMargin=18*mm,leftMargin=18*mm,topMargin=16*mm,bottomMargin=16*mm).build(story)
    return bio.getvalue()
