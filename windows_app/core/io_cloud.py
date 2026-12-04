from __future__ import annotations
from pathlib import Path
from io import BytesIO
import numpy as np

def clean_points(points: np.ndarray) -> np.ndarray:
    arr=np.asarray(points,dtype=np.float64)
    if arr.ndim!=2 or arr.shape[1]<3: raise ValueError("Ожидается массив минимум с тремя столбцами X, Y, Z.")
    arr=arr[:,:3]; arr=arr[np.isfinite(arr).all(axis=1)]
    if len(arr)<3: raise ValueError("После очистки осталось меньше трёх точек.")
    return arr

def _read_delimited(data: bytes, suffix: str) -> np.ndarray:
    text=data.decode("utf-8-sig",errors="replace")
    lines=[x.strip() for x in text.splitlines() if x.strip() and not x.lstrip().startswith("#")]
    if not lines: raise ValueError("Файл пуст.")
    first=lines[0]; delimiter=";" if ";" in first else ("," if "," in first else None); rows=[]
    for line in lines:
        parts=[p.strip() for p in line.split(delimiter)] if delimiter else line.split()
        if len(parts)<3: continue
        try:
            if delimiter==";": vals=[float(parts[0].replace(",",".")),float(parts[1].replace(",",".")),float(parts[2].replace(",","."))]
            else: vals=[float(parts[0]),float(parts[1]),float(parts[2])]
            rows.append(vals)
        except ValueError: continue
    if len(rows)<3: raise ValueError("Не удалось извлечь три числовых столбца X Y Z.")
    return clean_points(np.asarray(rows))

def load_cloud_from_bytes(data: bytes, filename: str) -> np.ndarray:
    suffix=Path(filename).suffix.lower()
    if suffix in (".xyz",".txt",".csv"): return _read_delimited(data,suffix)
    if suffix==".ply":
        from plyfile import PlyData
        v=PlyData.read(BytesIO(data))["vertex"].data
        return clean_points(np.column_stack((v["x"],v["y"],v["z"])))
    if suffix in (".las",".laz"):
        import laspy
        las=laspy.read(BytesIO(data))
        return clean_points(np.column_stack((las.x,las.y,las.z)))
    raise ValueError(f"Формат {suffix or '(без расширения)'} не поддерживается.")

def voxel_downsample(points: np.ndarray, voxel_xy: float, z_mode: str="mean") -> np.ndarray:
    p=clean_points(points)
    if voxel_xy<=0: return p
    origin=p[:,:2].min(axis=0); keys=np.floor((p[:,:2]-origin)/voxel_xy).astype(np.int64)
    _,inv=np.unique(keys,axis=0,return_inverse=True); n=int(inv.max())+1
    counts=np.bincount(inv); x=np.bincount(inv,weights=p[:,0])/counts; y=np.bincount(inv,weights=p[:,1])/counts
    if z_mode=="max":
        z=np.full(n,-np.inf); np.maximum.at(z,inv,p[:,2])
    else: z=np.bincount(inv,weights=p[:,2])/counts
    return np.column_stack((x,y,z))

def export_xyz(points: np.ndarray)->bytes:
    p=clean_points(points); return ("\n".join(f"{x:.6f} {y:.6f} {z:.6f}" for x,y,z in p)+"\n").encode()

def export_ply(points: np.ndarray)->bytes:
    p=clean_points(points); head=f"ply\nformat ascii 1.0\nelement vertex {len(p)}\nproperty double x\nproperty double y\nproperty double z\nend_header\n"
    body="\n".join(f"{x:.6f} {y:.6f} {z:.6f}" for x,y,z in p)
    return (head+body+"\n").encode("ascii")

def export_las(points: np.ndarray)->bytes:
    import laspy
    p=clean_points(points); hdr=laspy.LasHeader(point_format=3,version="1.2")
    hdr.scales=np.array([.001,.001,.001]); hdr.offsets=np.floor(p.min(axis=0)/1000)*1000
    las=laspy.LasData(hdr); las.x,las.y,las.z=p[:,0],p[:,1],p[:,2]
    bio=BytesIO(); las.write(bio); return bio.getvalue()

def export_laz(points: np.ndarray)->bytes:
    import laspy
    p=clean_points(points); hdr=laspy.LasHeader(point_format=3,version="1.2")
    hdr.scales=np.array([.001,.001,.001]); hdr.offsets=np.floor(p.min(axis=0)/1000)*1000
    las=laspy.LasData(hdr); las.x,las.y,las.z=p[:,0],p[:,1],p[:,2]
    bio=BytesIO(); las.write(bio,do_compress=True); return bio.getvalue()
