from __future__ import annotations
import sys, hashlib
from pathlib import Path
import numpy as np
import streamlit as st
import plotly.graph_objects as go
ROOT=Path(__file__).parent; sys.path.insert(0,str(ROOT))
from core.io_cloud import load_cloud_from_bytes,voxel_downsample,export_xyz,export_ply,export_las,export_laz
from core.surface import build_surface
from core.calculation import calculate_horizontal,calculate_surface_difference
from core.exports import json_bytes,csv_bytes,tin_obj_bytes,tin_ply_bytes,tin_dxf_bytes,pdf_report_bytes
from core.mesh import clipped_tin_mesh
from core.quality import analyze_cloud_quality

st.set_page_config(page_title="MineVolume",page_icon="⛰️",layout="wide")
st.title("⛰️ MineVolume")
st.caption("Обработка облаков точек, TIN и расчёт объёмов")
st.warning("Инженерный прототип. Не является аттестованным средством измерений. Проверяйте результаты независимой съёмкой.")
with st.sidebar:
    project=st.text_input("Название объекта","Куча № 1")
    mode=st.radio("Метод",["Объём относительно отметки","Сравнение двух поверхностей"])
    uploaded=st.file_uploader("Облако верхней поверхности",type=["xyz","txt","csv","ply","las","laz"])
    base_file=st.file_uploader("Нижняя поверхность",type=["xyz","txt","csv","ply","las","laz"]) if mode.startswith("Сравнение") else None
    boundary_text=st.text_area("Контур X Y (одна пара на строку). Пусто — выпуклая оболочка","",height=120)
    if mode.startswith("Объём"): base_z=st.number_input("Отметка основания Z, м",value=0.0,format="%.3f")
    else: grid_step=st.number_input("Шаг сетки, м",min_value=.02,max_value=5.,value=.25,step=.05)
    voxel=st.number_input("Шаг прореживания XY, м (0 — нет)",min_value=0.,max_value=10.,value=0.,step=.01)
    z_mode=st.selectbox("Z в ячейке",["mean","max"],format_func=lambda x:"Средняя" if x=="mean" else "Максимальная")
    run=st.button("Рассчитать",type="primary",use_container_width=True)
if uploaded is None:
    st.info("Загрузите облако точек XYZ/TXT/CSV, PLY или LAS/LAZ. В комплекте есть sample_data/demo_pyramid.xyz.")
    st.stop()
try:
    raw=load_cloud_from_bytes(uploaded.getvalue(),uploaded.name)
    pts=voxel_downsample(raw,float(voxel),z_mode)
    surface=build_surface(pts,boundary_text)
    quality=analyze_cloud_quality(pts)
except Exception as e:
    st.error(f"Ошибка загрузки или построения TIN: {e}"); st.stop()
a,b,c,d=st.columns(4); a.metric("Точек",f"{len(pts):,}".replace(","," ")); b.metric("Треугольников",f"{len(surface.tri.simplices):,}".replace(","," ")); c.metric("Площадь контура",f"{surface.boundary.area:.2f} м²"); d.metric("Шаг соседних точек",f"{quality['nearest_neighbor_median_m']:.3f} м")
st.caption(quality["quality_note"])
preview=pts[np.random.default_rng(42).choice(len(pts),min(50000,len(pts)),replace=False)]
fig=go.Figure(go.Scatter3d(x=preview[:,0],y=preview[:,1],z=preview[:,2],mode="markers",marker={"size":2,"color":preview[:,2],"colorscale":"Viridis"}))
if st.checkbox("Показать TIN"):
    try:
        v,f=clipped_tin_mesh(surface); fig.add_trace(go.Mesh3d(x=v[:,0],y=v[:,1],z=v[:,2],i=f[:,0],j=f[:,1],k=f[:,2],opacity=.3,name="TIN"))
    except Exception as e: st.warning(str(e))
bx,by=surface.boundary.exterior.xy
fig.add_trace(go.Scatter3d(x=list(bx),y=list(by),z=[float(np.median(pts[:,2]))]*len(bx),mode="lines",line={"color":"red","width":5},name="Контур"))
fig.update_layout(height=600,scene={"aspectmode":"data","xaxis_title":"X, м","yaxis_title":"Y, м","zaxis_title":"Z, м"})
st.plotly_chart(fig,use_container_width=True)
if run:
    try:
        if mode.startswith("Объём"):
            result=calculate_horizontal(surface,float(base_z)); boundary_source="Ручной контур" if boundary_text.strip() else "Выпуклая оболочка"
        else:
            if base_file is None: raise ValueError("Загрузите нижнюю поверхность.")
            bp=voxel_downsample(load_cloud_from_bytes(base_file.getvalue(),base_file.name),float(voxel),z_mode)
            result=calculate_surface_difference(pts,bp,surface.boundary,float(grid_step)); boundary_source="Общий контур"
        result.update({"project_name":project,"source_file":uploaded.name,"source_point_count":len(raw),"processed_point_count":len(pts),"boundary_source":boundary_source,**quality})
        st.session_state["mv_result"]=result; st.session_state["mv_points"]=pts; st.session_state["mv_surface"]=surface; st.session_state["mv_source"]=uploaded.name; st.session_state["mv_boundary"]=boundary_source
    except Exception as e: st.error(f"Расчёт не выполнен: {e}")
if "mv_result" in st.session_state:
    result=st.session_state["mv_result"]; st.subheader("Результат")
    cols=st.columns(4)
    for col,key,label in zip(cols,["volume_fill_m3","volume_cut_m3","net_volume_m3","projected_area_m2"],["Насыпь, м³","Выемка, м³","Чистый объём, м³","Площадь, м²"]): col.metric(label,f"{result.get(key,0) or 0:,.3f}".replace(","," "))
    st.json(result)
    surf=st.session_state["mv_surface"]; points=st.session_state["mv_points"]
    st.subheader("Экспорт")
    st.download_button("PDF-отчёт",pdf_report_bytes(result,st.session_state["mv_source"],len(points),st.session_state["mv_boundary"]), "MineVolume_Report.pdf")
    st.download_button("Результат JSON",json_bytes(result),"MineVolume_Result.json")
    st.download_button("Результат CSV",csv_bytes(result),"MineVolume_Result.csv")
    st.download_button("TIN DXF",tin_dxf_bytes(surf),"MineVolume_TIN.dxf")
    st.download_button("TIN OBJ",tin_obj_bytes(surf),"MineVolume_TIN.obj")
    st.download_button("TIN PLY",tin_ply_bytes(surf),"MineVolume_TIN.ply")
    st.download_button("Облако XYZ",export_xyz(points),"MineVolume_Cloud.xyz")
    st.download_button("Облако PLY",export_ply(points),"MineVolume_Cloud.ply")
    try: st.download_button("Облако LAS",export_las(points),"MineVolume_Cloud.las")
    except Exception as e: st.caption(f"LAS: {e}")
    try: st.download_button("Облако LAZ",export_laz(points),"MineVolume_Cloud.laz")
    except Exception as e: st.caption(f"LAZ: {e}")
