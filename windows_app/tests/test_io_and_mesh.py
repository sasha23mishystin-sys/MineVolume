import numpy as np
from core.io_cloud import load_cloud_from_bytes, export_ply
from core.surface import build_surface
from core.mesh import clipped_tin_mesh
from core.quality import analyze_cloud_quality

def test_xyz_and_semicolon_csv_import():
    xyz=b"X Y Z\n0 0 1\n1 0 1\n0 1 1\n"
    assert load_cloud_from_bytes(xyz,"test.xyz").shape==(3,3)
    csv=b"X;Y;Z\n0,0;0,0;1,0\n1,0;0,0;1,0\n0,0;1,0;1,0\n"
    pts=load_cloud_from_bytes(csv,"test.csv")
    assert np.allclose(pts[:,2],1.)

def test_tin_mesh_is_clipped():
    pts=np.array([[0,0,1],[2,0,1],[2,2,1],[0,2,1]],float)
    s=build_surface(pts,"0 0\n1 0\n1 2\n0 2")
    v,f=clipped_tin_mesh(s)
    area=sum(0.5*abs((v[b,0]-v[a,0])*(v[c,1]-v[a,1])-(v[b,1]-v[a,1])*(v[c,0]-v[a,0])) for a,b,c in f)
    assert abs(area-2.)<1e-8

def test_quality_stats():
    pts=np.array([[0,0,1],[1,0,1],[1,1,1],[0,1,1]],float)
    q=analyze_cloud_quality(pts)
    assert q["point_density_per_m2"]==4.
    assert q["duplicate_xy_count"]==0

def test_ply_double_precision():
    pts=np.array([[4300000.123456,6800000.654321,100.123456],
                  [4300001.123456,6800000.654321,100.123456],
                  [4300000.123456,6800001.654321,100.123456]])
    data=export_ply(pts)
    assert b"property double x" in data
    assert b"4300000.123456" in data
