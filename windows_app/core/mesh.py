from __future__ import annotations
import numpy as np
from shapely.geometry import Polygon
from shapely.ops import triangulate

def clipped_tin_mesh(surface):
    """Build a triangle mesh clipped to the selected calculation polygon."""
    vertices = []
    faces = []
    index_by_key = {}

    def add_vertex(x, y, z):
        key = (round(float(x), 9), round(float(y), 9))
        idx = index_by_key.get(key)
        if idx is None:
            idx = len(vertices)
            index_by_key[key] = idx
            vertices.append((float(x), float(y), float(z)))
        return idx

    for simplex in surface.tri.simplices:
        tri3 = surface.points[simplex]
        xy = tri3[:, :2]
        tri_poly = Polygon(xy)
        clipped = tri_poly.intersection(surface.boundary)
        if clipped.is_empty:
            continue
        origin_xy = xy[0].copy()
        local_xy = xy - origin_xy
        matrix = np.column_stack((local_xy, np.ones(3)))
        try:
            plane = np.linalg.solve(matrix, tri3[:, 2])
        except np.linalg.LinAlgError:
            continue
        parts = [clipped] if clipped.geom_type == "Polygon" else (
            list(clipped.geoms) if hasattr(clipped, "geoms") else []
        )
        for part in parts:
            if part.geom_type != "Polygon" or part.area <= 1e-12:
                continue
            for t in triangulate(part):
                if not part.covers(t):
                    continue
                coords = list(t.exterior.coords)[:3]
                if len(coords) != 3:
                    continue
                face = []
                for x, y in coords:
                    z = plane[0]*(x-origin_xy[0]) + plane[1]*(y-origin_xy[1]) + plane[2]
                    face.append(add_vertex(x, y, z))
                if len(set(face)) == 3:
                    faces.append(tuple(face))
    if not vertices or not faces:
        raise ValueError("Не удалось построить обрезанную TIN-сетку по выбранному контуру.")
    return np.asarray(vertices, dtype=float), np.asarray(faces, dtype=np.int64)
