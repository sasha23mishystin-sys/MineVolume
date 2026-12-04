import numpy as np
from core.surface import build_surface
from core.calculation import calculate_horizontal, calculate_surface_difference

def test_flat_square_volume():
    pts=np.array([[0,0,2],[2,0,2],[2,2,2],[0,2,2]],float)
    r=calculate_horizontal(build_surface(pts),0.)
    assert abs(r["volume_fill_m3"]-8.)<1e-8
    assert abs(r["projected_area_m2"]-4.)<1e-8

def test_pyramid_volume():
    pts=np.array([[-2,-2,0],[2,-2,0],[2,2,0],[-2,2,0],[0,0,3]],float)
    r=calculate_horizontal(build_surface(pts),0.)
    assert abs(r["volume_fill_m3"]-16.)<1e-7

def test_manual_boundary():
    pts=np.array([[0,0,1],[2,0,1],[2,2,1],[0,2,1]],float)
    s=build_surface(pts,"0 0\n1 0\n1 2\n0 2")
    r=calculate_horizontal(s,0.)
    assert abs(r["projected_area_m2"]-2.)<1e-8
    assert abs(r["volume_fill_m3"]-2.)<1e-8

def test_two_surface_comparison():
    from shapely.geometry import Polygon
    xy=np.array([[0,0],[2,0],[2,2],[0,2]],float)
    top=np.column_stack((xy,np.full(4,2.)))
    base=np.column_stack((xy,np.full(4,1.)))
    r=calculate_surface_difference(top,base,Polygon(xy),.1)
    assert abs(r["volume_fill_m3"]-4.)<1e-6
    assert abs(r["volume_cut_m3"])<1e-8
