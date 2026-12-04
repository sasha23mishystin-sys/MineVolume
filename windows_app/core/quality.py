from __future__ import annotations
import numpy as np
from scipy.spatial import cKDTree
from shapely.geometry import MultiPoint

def analyze_cloud_quality(points: np.ndarray, sample_size: int = 10000) -> dict:
    p = np.asarray(points, dtype=float)
    p = p[np.isfinite(p).all(axis=1)]
    if len(p) < 3:
        raise ValueError("Для контроля облака требуется минимум 3 корректные точки.")
    xy_unique = np.unique(p[:, :2], axis=0)
    hull = MultiPoint(xy_unique).convex_hull
    area = float(hull.area)
    rng = np.random.default_rng(2026)
    if len(p) > sample_size:
        idx = rng.choice(len(p), size=sample_size, replace=False)
        sample = p[idx]
    else:
        sample = p
    tree = cKDTree(p)
    distances, _ = tree.query(sample, k=2, workers=-1)
    nearest = distances[:, 1]
    return {
        "point_density_per_m2": float(len(p) / area) if area > 0 else None,
        "nearest_neighbor_median_m": float(np.median(nearest)),
        "nearest_neighbor_p95_m": float(np.percentile(nearest, 95)),
        "duplicate_xy_count": int(len(p) - len(xy_unique)),
        "unique_xy_count": int(len(xy_unique)),
        "quality_sample_count": int(len(sample)),
        "quality_note": "Плотность и расстояния описывают распределение точек, но не являются оценкой координатной точности.",
    }
