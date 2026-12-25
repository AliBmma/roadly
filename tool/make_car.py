"""Builds Taiz's original low-poly 3D car (GLB). glTF axes: +Y up, front = -Z."""
import numpy as np, trimesh
from trimesh.visual.material import PBRMaterial

def part(mesh, rgba, metal=0.2, rough=0.5):
    mesh.visual = trimesh.visual.TextureVisuals(material=PBRMaterial(
        baseColorFactor=rgba, metallicFactor=metal, roughnessFactor=rough))
    return mesh

def box(sx, sy, sz, cx, cy, cz):
    m = trimesh.creation.box(extents=[sx, sy, sz])
    m.apply_translation([cx, cy, cz]); return m

L, W = 4.4, 1.82
body_col = [30, 111, 224, 255]
glass = [20, 30, 48, 255]
parts = []
# lower body (slightly tapered by stacking two boxes)
parts.append(part(box(W, 0.55, L, 0, 0.58, 0), body_col, 0.5, 0.35))
parts.append(part(box(W * 0.96, 0.18, L * 0.96, 0, 0.94, 0.05), body_col, 0.5, 0.35))
# cabin (set back a little), glass band and roof
parts.append(part(box(W * 0.84, 0.42, 2.1, 0, 1.24, 0.35), glass, 0.1, 0.1))
parts.append(part(box(W * 0.86, 0.08, 1.85, 0, 1.49, 0.42), body_col, 0.5, 0.35))
# bumpers
parts.append(part(box(W * 0.98, 0.22, 0.12, 0, 0.42, -L / 2 - 0.02), [40, 40, 46, 255]))
parts.append(part(box(W * 0.98, 0.22, 0.12, 0, 0.42, L / 2 + 0.02), [40, 40, 46, 255]))
# headlights (front = -Z) and tail lights
for x in (-0.62, 0.62):
    parts.append(part(box(0.38, 0.12, 0.06, x, 0.72, -L / 2 - 0.01), [255, 245, 190, 255], 0, 0.2))
    parts.append(part(box(0.38, 0.12, 0.06, x, 0.74, L / 2 + 0.01), [220, 30, 40, 255], 0, 0.3))
# wheels
for z in (-1.35, 1.35):
    for x in (-W / 2 + 0.05, W / 2 - 0.05):
        wh = trimesh.creation.cylinder(radius=0.34, height=0.26, sections=20)
        wh.apply_transform(trimesh.transformations.rotation_matrix(np.pi / 2, [0, 0, 1]))
        wh.apply_translation([x, 0.34, z])
        parts.append(part(wh, [22, 22, 26, 255], 0.1, 0.8))

scene = trimesh.Scene()
for i, p in enumerate(parts):
    scene.add_geometry(p, node_name=f"part{i}")
scene.export('/tmp/roadly-repo/assets/models/taiz_car.glb')
r = trimesh.load('/tmp/roadly-repo/assets/models/taiz_car.glb')
print('ok', len(r.geometry), 'parts, bounds', np.round(r.bounds, 2).tolist())
