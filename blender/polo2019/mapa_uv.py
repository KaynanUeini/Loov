# Desenha o mapa (u,v) com as bordas de cada painel, para depuração.
import sys; sys.path.insert(0, '.')
import bpy, numpy as np
from PIL import Image, ImageDraw
import casca, superficie, paineis
from linhas import PAINEIS
bpy.ops.wm.read_factory_settings(use_empty=True)
g = casca.criar_guia(); S = superficie.Superficie(g)
W, H = 2400, 900
img = Image.new('RGB', (W, H), 'white'); d = ImageDraw.Draw(img)
px = lambda uv: (uv[0] * (W - 40) + 20, (1 - uv[1]) * (H - 40) + 20)
for j in range(12):
    d.line([px((0, j / 11)), px((1, j / 11))], fill=(220, 220, 220))
for y in np.arange(-2.0, 2.01, 0.25):
    pts = [px((S.u_de_y(y, v), v)) for v in np.linspace(0.15, 0.85, 8)]
    d.line(pts, fill=(235, 200, 200)); d.text(pts[0], f'{y:.2f}', fill=(200, 100, 100))
cores = [(200,0,0),(0,140,0),(0,0,200),(180,0,180),(0,150,150),(150,100,0),(90,90,90),(255,120,0),(0,0,0),(120,0,255),(0,200,100),(200,0,100),(60,120,200)]
for k, (nome, sp) in enumerate(PAINEIS.items()):
    c = cores[k % len(cores)]
    for lado in 'BTLR':
        uv = paineis.linha_uv(S, sp[lado], 40)
        d.line([px(p) for p in uv], fill=c, width=3)
    uvg = paineis.grade_painel(S, sp); cen = uvg[uvg.shape[0] // 2, uvg.shape[1] // 2]
    d.text(px(cen), nome, fill=c)
img.save('out/mapa_uv.png')
for a in [('iso', 0.02, 9.4), ('iso', 0.075, 11), ('r', 0.52, 1.365), ('r', 0, 1.385), ('iso', -0.745, 9.4), ('iso', 1.45, 9.4)]:
    uv = S.ancora(a); print(a, uv.round(3), S.P(*uv).round(3))
