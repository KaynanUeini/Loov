# Etapa 1: casca guia (Guide_Mesh) feita por lofting de seções transversais.
# Metade do carro (X >= 0), 100% quads, espelhada com Mirror (clipping) e Subdivision nível 4.
import bpy, bmesh, math
import numpy as np
from scipy.interpolate import PchipInterpolator as P
from medidas import D

# Estações principais ao longo de Y (seções transversais)
YK = [-1.80, -1.50, -1.22, -0.95, -0.75, -0.50, -0.20, 0.10, 0.50, 0.90, 1.20, 1.35, 1.50, 1.66]
def f(v): return P(YK, v)
# Alturas de cada seção
zb    = f([0.245, 0.22, 0.20, 0.19, 0.185, 0.18, 0.18, 0.18, 0.18, 0.18, 0.19, 0.21, 0.25, 0.29])   # base da lateral
zsh   = f([0.79, 0.83, 0.87, 0.89, 0.90, 0.915, 0.92, 0.925, 0.93, 0.94, 0.95, 0.955, 0.96, 0.96])  # vinco (tornado line)
zbelt = f([0.84, 0.90, 0.94, 0.965, 0.985, 0.995, 1.005, 1.015, 1.025, 1.035, 1.06, 1.07, 1.07, 1.06])  # linha de cintura / borda do capô
zrail = f([0.855, 0.915, 0.955, 0.98, 1.00, 1.15, 1.32, 1.41, 1.425, 1.418, 1.398, 1.382, 1.36, 1.33])  # calha do teto / coluna A
zt    = f([0.855, 0.93, 0.975, 1.00, 1.015, 1.20, 1.37, 1.455, 1.468, 1.46, 1.442, 1.428, 1.408, 1.38])  # centro (capô, para-brisa, teto)
# Larguras (meia largura)
wmax  = f([0.79, 0.845, 0.872, 0.8755, 0.8755, 0.8755, 0.8755, 0.8755, 0.8755, 0.8755, 0.875, 0.865, 0.84, 0.80])
wbelt = f([0.66, 0.74, 0.775, 0.79, 0.80, 0.805, 0.81, 0.81, 0.81, 0.805, 0.795, 0.78, 0.75, 0.70])
wrail = f([0.63, 0.71, 0.745, 0.76, 0.775, 0.73, 0.685, 0.665, 0.66, 0.655, 0.645, 0.63, 0.60, 0.55])

# Perfil da linha central na frente e atrás (y mais extremo em cada altura)
yfrente = P([0.10, 0.26, 0.40, 0.55, 0.68, 0.76, 0.83, 0.90], [-1.86, -1.975, -2.015, -2.0285, -2.015, -1.985, -1.92, -1.82])
ytras   = P([0.15, 0.30, 0.45, 0.60, 0.80, 0.95, 1.06, 1.18, 1.28, 1.36, 1.45], [1.86, 1.98, 2.02, 2.0285, 2.02, 2.0, 1.965, 1.90, 1.83, 1.76, 1.68])

NP = 12  # pontos por meia seção (cage)

def secao(y):
    """Meia seção transversal: lista de (x, z) da base (centro) até o topo (centro)."""
    b, s, be, ra, t = zb(y), zsh(y), zbelt(y), zrail(y), zt(y)
    wm, wbl, wr = wmax(y), wbelt(y), wrail(y)
    return [
        (0.0,          b - 0.03),                 # 0 base, centro
        (wm * 0.50,    b - 0.028),                # 1 assoalho
        (wm - 0.10,    b - 0.004),                # 2 canto inferior da soleira
        (wm - 0.045,   b + 0.07),                 # 3 soleira (recuada)
        (wm,           b + 0.47 * (s - b)),       # 4 barriga da porta (largura máxima)
        (wm - 0.014,   s - 0.035),                # 5 logo abaixo do vinco
        (wm - 0.024,   s),                        # 6 vinco (tornado line)
        (wbl,          be),                       # 7 cintura
        (wbl - 0.35 * (wbl - wr) + 0.004, be + 0.45 * (ra - be)),  # 8 meio do vidro lateral
        (wr,           ra),                       # 9 calha do teto
        (wr * 0.55,    t - 0.014),                # 10 abaulamento do teto/capô
        (0.0,          t),                        # 11 topo, centro
    ]

def superelipse(phi, n):
    c, s = math.cos(phi), math.sin(phi)
    return (abs(c) ** (2.0 / n)) * (1 if c >= 0 else -1), abs(s) ** (2.0 / n)

import os
NR_CORPO = int(os.environ.get('NR_CORPO', '24'))   # anéis do corpo (entre bico e traseira)
AJUSTADO = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'cage_ajustado.npy')

def aneis():
    """Lista de anéis (cada um com NP pontos 3D): bico, corpo e traseira.
    Se existir o cage ajustado à referência (ajuste.py), ele é usado no lugar das tabelas."""
    if os.path.exists(AJUSTADO) and not os.environ.get('SEM_AJUSTE'):
        C = np.load(AJUSTADO)
        if C.shape == (NR_CORPO + 8, NP, 3):
            return [[tuple(p) for p in r] for r in C]
    ys = np.linspace(YK[0], YK[-1], NR_CORPO)
    corpo = [[(x, y, z) for x, z in secao(y)] for y in ys]
    # bico: a primeira seção se fecha em superelipse até a linha central (x=0)
    y0, sec0 = ys[0], secao(ys[0])
    bico = []
    for k in range(4, 0, -1):
        phi = k / 4 * math.pi / 2
        c, s = superelipse(phi, 2.2)
        bico.append([(x * c, y0 - (y0 - float(yfrente(z))) * s, z) for x, z in sec0])
    y1, sec1 = ys[-1], secao(ys[-1])
    tras = []
    for k in range(1, 5):
        phi = k / 4 * math.pi / 2
        c, s = superelipse(phi, 2.6)
        tras.append([(x * c, y1 + (float(ytras(z)) - y1) * s, z) for x, z in sec1])
    return bico + corpo + tras

def criar_guia():
    rings = aneis()
    nr = len(rings)
    me = bpy.data.meshes.new('Guide_Mesh')
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new('uv')
    vs = [[bm.verts.new(p) for p in r] for r in rings]
    for i in range(nr - 1):
        for j in range(NP - 1):
            # ordem dos vértices escolhida para a normal apontar para fora (+X)
            fc = bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
            for lp in fc.loops:
                ii = i if lp.vert in (vs[i][j], vs[i][j + 1]) else i + 1
                jj = j if lp.vert in (vs[i][j], vs[i + 1][j]) else j + 1
                lp[uv].uv = (ii / (nr - 1), jj / (NP - 1))
    # vértices exatamente em x=0 para o clipping do Mirror
    for r in vs:
        r[0].co.x = 0; r[-1].co.x = 0
    for v in vs[0] + vs[-1]:
        v.co.x = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new('Guide_Mesh', me)
    bpy.context.scene.collection.objects.link(ob)
    m = ob.modifiers.new('Mirror', 'MIRROR'); m.use_axis = (True, False, False); m.use_clip = True; m.use_mirror_merge = True
    s = ob.modifiers.new('Subdivision', 'SUBSURF'); s.levels = 4; s.render_levels = 4; s.uv_smooth = 'NONE'  # UV linear: vira grade regular (u, v) usada para mapear os painéis
    for p in me.polygons: p.use_smooth = True
    ob.hide_render = True
    return ob

if __name__ == '__main__':
    pass
