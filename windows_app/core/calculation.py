from __future__ import annotations
import numpy as np
from shapely.geometry import Polygon
from scipy.interpolate import LinearNDInterpolator
from core.surface import TinSurface, get_surface_polygon_parts

def _clip(poly, positive):
    out=[]
    for i,a in enumerate(poly):
        b=poly[(i+1)%len(poly)]
        ina=a[2]>=-1e-12 if positive else a[2]<=1e-12
        inb=b[2]>=-1e-12 if positive else b[2]<=1e-12
        if ina and inb: out.append(b.copy())
        elif ina and not inb: out.append(a+(a[2]/(a[2]-b[2]))*(b-a))
        elif not ina and inb:
            out.append(a+(a[2]/(a[2]-b[2]))*(b-a)); out.append(b.copy())
    return np.asarray(out,dtype=float) if out else np.empty((0,3))

def _area_centroid(xy):
    o=xy[0]; q=xy-o; x,y=q[:,0],q[:,1]; xn,yn=np.roll(x,-1),np.roll(y,-1)
    c=x*yn-xn*y; a2=c.sum()
    if abs(a2)<1e-14: return 0.,np.array([np.nan,np.nan])
    cent=np.array([((x+xn)*c).sum()/(3*a2),((y+yn)*c).sum()/(3*a2)])+o
    return abs(a2)/2,cent

def _integrate(poly):
    if len(poly)<3: return 0.
    area,cent=_area_centroid(poly[:,:2])
    if area<=0:return 0.
    o=poly[0,:2]; q=poly[:,:2]-o
    A=np.column_stack((q,np.ones(len(q))))
    coef,*_=np.linalg.lstsq(A,poly[:,2],rcond=None)
    h=coef[0]*(cent[0]-o[0])+coef[1]*(cent[1]-o[1])+coef[2]
    return abs(float(h)*area)

def calculate_horizontal(surface: TinSurface, base_z: float)->dict:
    fill=cut=projected=surface_area=0.; tri_count=parts_count=0; max_h=-np.inf; min_h=np.inf
    for simplex in surface.tri.simplices:
        tri=surface.points[simplex]; xy=tri[:,:2]; origin=xy[0].copy()
        try: plane=np.linalg.solve(np.column_stack((xy-origin,np.ones(3))),tri[:,2])
        except np.linalg.LinAlgError: continue
        geom=Polygon(xy).intersection(surface.boundary); parts=get_surface_polygon_parts(geom)
        if not parts: continue
        grad=float(np.sqrt(1+plane[0]**2+plane[1]**2))
        for part in parts:
            coords=np.asarray(part.exterior.coords[:-1],dtype=float)
            if len(coords)<3: continue
            h=plane[0]*(coords[:,0]-origin[0])+plane[1]*(coords[:,1]-origin[1])+plane[2]-base_z
            poly=np.column_stack((coords,h))
            fill+=_integrate(_clip(poly,True)); cut+=_integrate(_clip(poly,False))
            projected+=float(part.area); surface_area+=float(part.area)*grad
            max_h=max(max_h,float(h.max())); min_h=min(min_h,float(h.min())); parts_count+=1
        tri_count+=1
    return {"calculation_method":"TIN vs horizontal plane","base_z_m":float(base_z),
      "volume_fill_m3":float(fill),"volume_cut_m3":float(cut),"net_volume_m3":float(fill-cut),
      "projected_area_m2":float(projected),"surface_area_m2":float(surface_area),
      "max_height_above_base_m":float(max_h) if np.isfinite(max_h) else None,
      "min_height_above_base_m":float(min_h) if np.isfinite(min_h) else None,
      "triangle_count":int(tri_count),"clipped_polygon_parts":int(parts_count),
      "boundary_area_m2":float(surface.boundary.area),"boundary_perimeter_m":float(surface.boundary.length),
      "mean_fill_height_m":float(fill/projected) if projected>0 else None,
      "notes":"Интегрирование линейной TIN-поверхности по выбранному контуру; точность зависит от исходного облака и корректности границы."}

def calculate_surface_difference(top_points,base_points,boundary,grid_step,max_cells=1000000)->dict:
    top=np.asarray(top_points,float); base=np.asarray(base_points,float)
    def unique(p):
        p=p[np.isfinite(p).all(axis=1)]; xy,inv=np.unique(p[:,:2],axis=0,return_inverse=True)
        return np.column_stack((xy,np.bincount(inv,weights=p[:,2])/np.bincount(inv)))
    top,base=unique(top),unique(base)
    if len(top)<3 or len(base)<3: raise ValueError("Для каждой поверхности требуется минимум 3 уникальные точки XY.")
    ot=top[:,:2].mean(axis=0); ob=base[:,:2].mean(axis=0)
    it=LinearNDInterpolator(top[:,:2]-ot,top[:,2],fill_value=np.nan)
    ib=LinearNDInterpolator(base[:,:2]-ob,base[:,2],fill_value=np.nan)
    xmin=max(top[:,0].min(),base[:,0].min()); xmax=min(top[:,0].max(),base[:,0].max())
    ymin=max(top[:,1].min(),base[:,1].min()); ymax=min(top[:,1].max(),base[:,1].max())
    if xmax<=xmin or ymax<=ymin: raise ValueError("Поверхности не имеют общей области XY.")
    nx=max(2,int(np.ceil((xmax-xmin)/grid_step))+1); ny=max(2,int(np.ceil((ymax-ymin)/grid_step))+1)
    if nx*ny>max_cells: raise ValueError(f"Сетка {nx}×{ny} превышает лимит {max_cells:,} узлов.")
    xs=np.linspace(xmin,xmax,nx); ys=np.linspace(ymin,ymax,ny); xx,yy=np.meshgrid(xs,ys)
    zt=it(xx-ot[0],yy-ot[1]); zb=ib(xx-ob[0],yy-ob[1]); d=zt-zb
    fill=cut=area=surf=0.; cells=0
    for j in range(ny-1):
      for i in range(nx-1):
        ids=[(j,i),(j,i+1),(j+1,i+1),(j+1,i)]
        if not all(np.isfinite(d[a,b]) for a,b in ids): continue
        for trip in ((0,1,2),(0,2,3)):
          xy=np.array([[xx[ids[k]] , yy[ids[k]]] for k in trip],float)
          h=np.array([d[ids[k]] for k in trip],float)
          geom=Polygon(xy) if boundary is None else Polygon(xy).intersection(boundary)
          parts=get_surface_polygon_parts(geom)
          if not parts: continue
          o=xy[0]; coeff=np.linalg.solve(np.column_stack((xy-o,np.ones(3))),h)
          for part in parts:
            coords=np.asarray(part.exterior.coords[:-1],float)
            hh=coeff[0]*(coords[:,0]-o[0])+coeff[1]*(coords[:,1]-o[1])+coeff[2]
            pp=np.column_stack((coords,hh)); fill+=_integrate(_clip(pp,True)); cut+=_integrate(_clip(pp,False))
            area+=part.area; cells+=1
    return {"calculation_method":"Сравнение поверхностей по общей регулярной сетке",
      "volume_fill_m3":float(fill),"volume_cut_m3":float(cut),"net_volume_m3":float(fill-cut),
      "projected_area_m2":float(area),"surface_area_m2":None,"grid_step_requested_m":float(grid_step),
      "actual_grid_step_x_m":float((xmax-xmin)/(nx-1)),"actual_grid_step_y_m":float((ymax-ymin)/(ny-1)),
      "grid_step_m":float(grid_step),"cells_used":int(cells),
      "max_height_difference_m":float(np.nanmax(d)),"min_height_difference_m":float(np.nanmin(d)),
      "notes":"Сравнение выполнено на общей регулярной сетке; повторите расчёт с меньшим шагом для оценки сходимости."}
