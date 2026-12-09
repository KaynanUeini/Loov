# Desenha as bordas (arestas com 1 face) dos painéis da referência em vistas com grade de 0,1 m.
import bpy, bmesh, numpy as np, sys
from PIL import Image, ImageDraw
bpy.ops.wm.open_mainfile(filepath='/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend')
CORES = {'body': (200,200,200), 'bonnet_ok': (255,80,80), 'boot_ok': (80,255,80), 'bump_front_o': (80,160,255), 'bump_rear_ok': (255,200,0),
         'door_rf_ok': (255,0,255), 'door_rr_ok': (0,255,255), 'far': (255,128,0), 'led': (255,255,255), 'cam': (150,90,255), 'misc': (120,120,60)}
segs = {}
for ob in bpy.data.objects:
    nome = ob.name.split('/')[0].split('.')[0]
    if nome not in CORES: continue
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.verts.ensure_lookup_table()
    S = [(e.verts[0].co.copy(), e.verts[1].co.copy()) for e in bm.edges if len(e.link_faces) == 1]
    S += [(e.verts[0].co.copy(), e.verts[1].co.copy()) for e in bm.edges if len(e.link_faces) == 2 and e.link_faces[0].material_index != e.link_faces[1].material_index]
    segs.setdefault(nome, []).extend(S); bm.free()
np.save('/tmp/claude-0/s/106387107296/scratchpad/ref/contornos.npy', {k: np.array([[tuple(a), tuple(b)] for a, b in v]) for k, v in segs.items()}, allow_pickle=True)
def vista(nome, eixos, xr, yr, filtro, px=400):
    W, H = int((xr[1]-xr[0])*px), int((yr[1]-yr[0])*px)
    im = Image.new('RGB', (W, H), (20,20,20)); d = ImageDraw.Draw(im)
    tr = lambda a, b: ((a - xr[0]) * px, H - (b - yr[0]) * px)
    for g in np.arange(np.ceil(xr[0]*10)/10, xr[1], 0.1):
        d.line([tr(g, yr[0]), tr(g, yr[1])], fill=(60,60,60) if abs(g*2-round(g*2))>1e-6 else (110,110,110)); d.text(tr(g, yr[0]+0.01), f'{g:.1f}', fill=(160,160,160))
    for g in np.arange(np.ceil(yr[0]*10)/10, yr[1], 0.1):
        d.line([tr(xr[0], g), tr(xr[1], g)], fill=(60,60,60) if abs(g*2-round(g*2))>1e-6 else (110,110,110)); d.text(tr(xr[0]+0.01, g), f'{g:.1f}', fill=(160,160,160))
    for k, S in segs.items():
        for a, b in S:
            if not (filtro(a) and filtro(b)): continue
            d.line([tr(a[eixos[0]], a[eixos[1]]), tr(b[eixos[0]], b[eixos[1]])], fill=CORES[k], width=2)
    im.save(f'/tmp/claude-0/s/106387107296/scratchpad/ref/cont_{nome}.png')
vista('lateral', (1, 2), (-2.1, 2.1), (0.0, 1.45), lambda p: p[0] > 0.45)
vista('frente', (0, 2), (-0.05, 0.95), (0.0, 1.45), lambda p: p[1] < -0.6 and p[0] > -0.01)
vista('tras', (0, 2), (-0.05, 0.95), (0.0, 1.45), lambda p: p[1] > 0.9 and p[0] > -0.01)
vista('topo', (1, 0), (-2.1, 2.1), (-0.02, 0.95), lambda p: p[2] > 0.6)
