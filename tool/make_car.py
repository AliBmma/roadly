"""Builds Waddini's original 3D car model (generic sedan, low-poly but rounded).
glTF axes: +Y up, front of the car = -Z. Output: assets/models/taiz_car.glb"""
import numpy as np, trimesh
from shapely.geometry import Polygon
from trimesh.visual.material import PBRMaterial

def mat(rgba, metal=0.2, rough=0.5):
    return trimesh.visual.TextureVisuals(material=PBRMaterial(
        baseColorFactor=rgba, metallicFactor=metal, roughnessFactor=rough))

def side_extrude(points, width, rgba, metal=0.2, rough=0.5, round_r=0.06):
    """Side profile (x = along car, front negative; y = height) extruded across."""
    poly = Polygon(points).buffer(round_r, join_style=1).buffer(-round_r, join_style=1)
    m = trimesh.creation.extrude_polygon(poly, width)
    m.apply_translation([0, 0, -width / 2])
    m.apply_transform(trimesh.transformations.rotation_matrix(-np.pi / 2, [0, 1, 0]))
    m.visual = mat(rgba, metal, rough)
    return m

L, W = 4.5, 1.84
BODY = [26, 104, 222, 255]
GLASS = [22, 32, 48, 255]
DARK = [28, 28, 32, 255]
parts = []

# Lower body up to the belt line, with a sloping hood and trunk.
body = [(-2.25, 0.30), (-2.28, 0.52), (-2.18, 0.74), (-1.70, 0.86), (-0.95, 0.96),
        (1.45, 0.99), (2.05, 0.95), (2.25, 0.80), (2.26, 0.52), (2.20, 0.30)]
parts.append(side_extrude(body, W, BODY, 0.6, 0.3, 0.10))
# Greenhouse (windows), slightly narrower.
glass = [(-0.95, 0.94), (-0.18, 1.40), (0.78, 1.41), (1.48, 0.97)]
parts.append(side_extrude(glass, W * 0.86, GLASS, 0.1, 0.08, 0.04))
# Roof panel on top of the glass and the pillars.
roof = [(-0.12, 1.36), (0.74, 1.37), (0.70, 1.445), (-0.08, 1.44)]
parts.append(side_extrude(roof, W * 0.84, BODY, 0.6, 0.3, 0.02))
pillar = [(0.74, 1.37), (0.82, 1.38), (1.50, 0.98), (1.40, 0.97)]
parts.append(side_extrude(pillar, W * 0.865, BODY, 0.6, 0.3, 0.01))
# Black lower trim / bumpers.
trim = [(-2.27, 0.26), (2.22, 0.26), (2.22, 0.40), (-2.27, 0.40)]
parts.append(side_extrude(trim, W * 1.01, DARK, 0.1, 0.8, 0.05))

def box(sx, sy, sz, c, rgba, metal=0.1, rough=0.4):
    m = trimesh.creation.box(extents=[sx, sy, sz]); m.apply_translation(c); m.visual = mat(rgba, metal, rough); return m

# Lights, grille, mirrors.
for x in (-0.62, 0.62):
    parts.append(box(0.42, 0.10, 0.10, [x, 0.72, -2.21], [255, 246, 200, 255], 0, 0.15))
    parts.append(box(0.40, 0.11, 0.08, [x, 0.78, 2.22], [214, 26, 38, 255], 0, 0.3))
parts.append(box(0.78, 0.13, 0.06, [0, 0.58, -2.26], DARK))
for x in (-W / 2 - 0.06, W / 2 + 0.06):
    parts.append(box(0.16, 0.10, 0.22, [x, 1.0, -0.78], BODY, 0.6, 0.3))

# Wheels: tyre + silver rim.
for z in (-1.42, 1.38):
    for side in (-1, 1):
        x = side * (W / 2 - 0.10)
        tyre = trimesh.creation.cylinder(radius=0.36, height=0.26, sections=28)
        tyre.apply_transform(trimesh.transformations.rotation_matrix(np.pi / 2, [0, 0, 1]))
        tyre.apply_translation([x, 0.36, z]); tyre.visual = mat(DARK, 0.0, 0.9); parts.append(tyre)
        rim = trimesh.creation.cylinder(radius=0.22, height=0.04, sections=24)
        rim.apply_transform(trimesh.transformations.rotation_matrix(np.pi / 2, [0, 0, 1]))
        rim.apply_translation([x + side * 0.13, 0.36, z]); rim.visual = mat([200, 204, 210, 255], 0.9, 0.25); parts.append(rim)

scene = trimesh.Scene()
for i, p in enumerate(parts):
    scene.add_geometry(p, node_name=f"part{i}")
scene.export('assets/models/taiz_car.glb')
check = trimesh.load('assets/models/taiz_car.glb')
print('car:', len(check.geometry), 'parts, bounds', np.round(check.bounds, 2).tolist())
