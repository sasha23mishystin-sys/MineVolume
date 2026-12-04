from __future__ import annotations
from dataclasses import dataclass
import numpy as np
from scipy.spatial import Delaunay, QhullError
from shapely.geometry import MultiPoint, Polygon, GeometryCollection
from shapely.validation import explain_validity

@dataclass
class TinSurface:
    points: np.ndarray
    tri: Delaunay
    boundary: Polygon
    source_count: int

    @property
    def triangles(self):
        return self.tri.simplices

def parse_boundary(text: str, points: np.ndarray) -> Polygon:
    text = (text or "").strip()
    if not text:
        hull = MultiPoint(points[:, :2]).convex_hull
        if not isinstance(hull, Polygon) or hull.area <= 0:
            raise ValueError("Не удалось построить выпуклую оболочку облака.")
        return hull
    coords = []
    for line_no, line in enumerate(text.splitlines(), start=1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.replace(",", " ").replace(";", " ").split()
        if len(parts) < 2:
            raise ValueError(f"Контур: строка {line_no} должна содержать X Y.")
        try:
            coords.append((float(parts[0]), float(parts[1])))
        except ValueError as exc:
            raise ValueError(f"Контур: нечисловые координаты в строке {line_no}.") from exc
    if len(coords) < 3:
        raise ValueError("Для контура требуется минимум 3 вершины.")
    poly = Polygon(coords)
    if not poly.is_valid:
        reason = explain_validity(poly)
        poly = poly.buffer(0)
        if poly.is_empty or not poly.is_valid:
            raise ValueError(f"Некорректный контур: {reason}")
    if poly.geom_type != "Polygon" or poly.area <= 0:
        raise ValueError("Контур должен образовывать один непустой полигон без самопересечений.")
    hull = MultiPoint(points[:, :2]).convex_hull
    if not hull.buffer(1e-8).covers(poly):
        raise ValueError("Контур выходит за пределы выпуклой оболочки облака точек.")
    return poly

def build_surface(points: np.ndarray, boundary_text: str = "") -> TinSurface:
    p = np.asarray(points, dtype=np.float64)
    p = p[np.isfinite(p).all(axis=1)]
    if len(p) < 3:
        raise ValueError("Для TIN требуется минимум 3 точки.")
    xy = p[:, :2]
    unique_xy, inverse = np.unique(xy, axis=0, return_inverse=True)
    sums = np.bincount(inverse, weights=p[:, 2])
    counts = np.bincount(inverse)
    z = sums / counts
    verts = np.column_stack((unique_xy, z))
    if len(verts) < 3:
        raise ValueError("После объединения совпадающих XY осталось меньше 3 точек.")
    try:
        xy_origin = verts[:, :2].mean(axis=0)
        tri = Delaunay(verts[:, :2] - xy_origin)
    except QhullError as exc:
        raise ValueError("TIN не построен: точки коллинеарны или геометрически вырождены.") from exc
    boundary = parse_boundary(boundary_text, verts)
    return TinSurface(verts, tri, boundary, len(points))

def get_surface_polygon_parts(geom):
    if geom.is_empty:
        return []
    if geom.geom_type == "Polygon":
        return [geom]
    if geom.geom_type in ("MultiPolygon", "GeometryCollection"):
        out = []
        for g in geom.geoms:
            out.extend(get_surface_polygon_parts(g))
        return out
    return []
