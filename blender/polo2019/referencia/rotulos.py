# Mapa de rótulos por vista: lança raios ortográficos e registra qual peça/material da referência é vista.
import bpy, numpy as np, mathutils
from mathutils.bvhtree import BVHTree
from PIL import Image
bpy.ops.wm.open_mainfile(filepath='/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend')
GRUPOS = ['body', 'bonnet_ok', 'boot_ok', 'bump_front_o', 'bump_rear_ok', 'door_rf_ok', 'door_rr_ok', 'far', 'led', 'cam', 'misc', 'wheel']
V, F, LAB, MAT = [], [], [], []
for ob in bpy.data.objects:
    g = ob.name.split('/')[0].split('.')[0]
    if g not in GRUPOS: continue
    b = len(V); V += [tuple(v.co) for v in ob.data.vertices]
    for p in ob.data.polygons:
        F.append(tuple(b + i for i in p.vertices)); LAB.append(GRUPOS.index(g)); MAT.append(ob.data.materials[p.material_index].name)
bvh = BVHTree.FromPolygons(V, F)
mats = sorted(set(MAT)); MI = np.array([mats.index(m) for m in MAT]); LAB = np.array(LAB)
print(mats)
R = 0.005
def mapa(nome, o_fn, d, ar, br):
    A = np.arange(*ar, R); Bv = np.arange(*br, R)
    L = np.full((len(Bv), len(A)), -1); M = np.full((len(Bv), len(A)), -1); P = np.full((len(Bv), len(A), 3), np.nan)
    dv = mathutils.Vector(d)
    for i, b in enumerate(Bv):
        for j, a in enumerate(A):
            h, n, f, _ = bvh.ray_cast(mathutils.Vector(o_fn(a, b)), dv, 10)
            if h is not None: L[i, j] = LAB[f]; M[i, j] = MI[f]; P[i, j] = h
    np.savez(f'rot_{nome}.npz', L=L, M=M, P=P, A=A, B=Bv)
    pal = np.array([(200,200,200),(255,80,80),(80,255,80),(80,160,255),(255,200,0),(255,0,255),(0,255,255),(255,128,0),(255,255,255),(150,90,255),(120,120,60),(60,60,60),(0,0,0)])
    Image.fromarray(pal[L][::-1].astype(np.uint8)).save(f'rot_{nome}.png')
mapa('lateral', lambda y, z: (3, y, z), (-1, 0, 0), (-2.1, 2.1), (0, 1.45))
mapa('frente', lambda x, z: (x, -4, z), (0, 1, 0), (0, 0.95), (0, 1.45))
mapa('tras', lambda x, z: (x, 4, z), (0, -1, 0), (0, 0.95), (0, 1.45))
mapa('topo', lambda y, x: (x, y, 3), (0, 0, -1), (-2.1, 2.1), (0, 0.95))
