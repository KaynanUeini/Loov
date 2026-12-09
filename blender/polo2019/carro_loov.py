# Carro colecionável Loov (hatch inspirado no Polo 2019, com diferenças propositais).
# A carroceria é amostrada da referência por raios numa grade própria (capsula: bico, corpo, traseira),
# depois suavizada. Diferenças: grade e entradas em colmeia, rodas próprias, sem logos/letreiros,
# retrovisores próprios, assinatura de LED dos faróis/lanternas levemente diferente.
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, math, numpy as np, mathutils
from mathutils.bvhtree import BVHTree

class Poli:
    """Polígono 2D com teste ponto-dentro (paridade de cruzamentos)."""
    def __init__(self, pts): self.p = np.array(pts, float)
    @staticmethod
    def contains_points(poli, q):
        p = poli.p; x, y = q[:, 0], q[:, 1]; dentro = np.zeros(len(q), bool)
        for (x1, y1), (x2, y2) in zip(p, np.roll(p, -1, 0)):
            c = ((y1 > y) != (y2 > y)) & (x < (x2 - x1) * (y - y1) / ((y2 - y1) + 1e-12) + x1)
            dentro ^= c
        return dentro
import materiais, rodas, estudio

REF = '/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend'
FORA = ('wheel', 'steering', 'interior', 'int1', 'int2', 'int3', 'misc2')

def categoria(nome, mat):
    """Categoria visual de uma face da referência."""
    if nome.startswith('cam/Agrupar#28') or nome.startswith(('far/Agrupar#1', 'far/Agrupar#25', 'led/Agrupar#2', 'led/Agrupar#26')): return 'farol'
    if nome.startswith(('cam/Agrupar#31', 'far/Agrupar#29', 'led')): return 'lanterna'
    if nome.startswith('cam'): return 'vidro'
    if nome.startswith('bump_front_o/'): return 'neblina'
    if nome == 'far': return 'plastico'
    if mat == 'm_406507' or mat == 'm_456507': return 'plastico'
    if mat == 'm_3e6507': return 'lente'
    if mat == 'm_3d6507': return 'cromo'
    if mat in ('m_486507', 'm_446507'): return 'lanterna'
    return 'pintura'

def referencia():
    with bpy.data.libraries.load(REF) as (a, b): b.objects = list(a.objects)
    V, F, CAT, PAI = [], [], [], []
    espelho = []
    for ob in b.objects:
        if ob.name.startswith(FORA): continue
        base = len(V); co = [tuple(v.co) for v in ob.data.vertices]; V += co
        raiz = ob.name.split('/')[0].split('.')[0]
        if raiz == 'door_rf_ok': espelho += [c for c in co if c[0] > 0.885]
        for p in ob.data.polygons:
            F.append(tuple(base + i for i in p.vertices))
            CAT.append(categoria(ob.name, ob.data.materials[p.material_index].name)); PAI.append(raiz)
    return BVHTree.FromPolygons(V, F), CAT, PAI, np.array(espelho)

# ---- base: limite da casca guia ajustada (grade regular u x v, meia carroceria) ----------
def dobrar(A, eixo):
    """Insere pontos médios ao longo de um eixo (dobra a resolução)."""
    A = np.moveaxis(A, eixo, 0); B = np.empty((2 * len(A) - 1,) + A.shape[1:]); B[0::2] = A; B[1::2] = (A[1:] + A[:-1]) / 2
    return np.moveaxis(B, 0, eixo)

def filtro_maioria(C, raio=1):
    """Arredonda as fronteiras entre categorias (moda numa janela)."""
    from scipy.ndimage import uniform_filter
    cats = sorted(set(C.ravel())); idx = np.vectorize(cats.index)(C)
    votos = np.stack([uniform_filter((idx == k).astype(float), 2 * raio + 1, mode='nearest') for k in range(len(cats))])
    return np.array(cats, object)[votos.argmax(0)]

REFD = '/tmp/claude-0/s/106387107296/scratchpad/ref'
def mapa_liso(nome, eixo, sigma_px):
    """Mapa de profundidade da referência numa vista (só chapa pintada), suavizado com gaussiana normalizada."""
    from scipy.ndimage import gaussian_filter
    from scipy.interpolate import RegularGridInterpolator as RGI
    d = np.load(f'{REFD}/rot_{nome}.npz'); L, Mm, Pp, A, B = d['L'], d['M'], d['P'], d['A'], d['B']
    ok = np.isin(L, [0, 1, 2, 3, 4, 5, 6]) & (Mm == 0) & ~np.isnan(Pp[..., eixo]) & (Pp[..., 0] < 0.88) & (Pp[..., 2] < 1.395)
    if nome == 'topo': ok &= Pp[..., 1] < 1.62
    v = np.where(ok, Pp[..., eixo], 0.0)
    num = gaussian_filter(v, sigma_px); den = gaussian_filter(ok.astype(float), sigma_px)
    sm = np.where(den > 0.3, num / np.maximum(den, 1e-9), np.nan)
    f = RGI((B, A), np.nan_to_num(sm), bounds_error=False, fill_value=np.nan)
    g = RGI((B, A), (den > 0.3).astype(float) * (ok | (den > 0.6)), bounds_error=False, fill_value=0)
    return f, g

def alisar_por_vistas(P, N, C):
    """Tira o facetado: cada ponto pintado é levado, no eixo da vista que ele encara, ao mapa liso da referência."""
    tinta = C == 'pintura'; P = P.copy()
    for nome, eixo, cols, comp, sinal, sig in (('topo', 2, (0, 1), 2, 1, 14), ('lateral', 0, (2, 1), 0, 1, 4),
                                                ('frente', 1, (2, 0), 1, -1, 5), ('tras', 1, (2, 0), 1, 1, 5)):
        f, g = mapa_liso(nome, eixo, sig)
        q = np.stack([P[..., cols[0]], P[..., cols[1]]], -1).reshape(-1, 2)
        alvo = f(q).reshape(P.shape[:2]); val = g(q).reshape(P.shape[:2]) > 0.5
        nc = np.clip(sinal * N[..., comp], 0, 1)
        w = np.clip((nc - 0.55) / 0.3, 0, 1); w = w * w * (3 - 2 * w)
        m = tinta & val & ~np.isnan(alvo) & (np.abs(alvo - P[..., eixo]) < (0.07 if nome == 'topo' else 0.03))
        P[..., eixo] = np.where(m, P[..., eixo] + w * (alvo - P[..., eixo]), P[..., eixo])
    return P

def relaxar_tudo(P, C, Q, it=int(os.environ.get('RELAX', '30'))):
    """Remalha por relaxamento: Laplaciano em 3D e volta à superfície original (find_nearest).
    Desfaz as dobras da parametrização; as categorias são relidas da superfície original."""
    nu, nv = P.shape[:2]
    V = [tuple(p) for p in P.reshape(-1, 3)]; F = []; dono = []
    for i in range(nu - 1):
        for j in range(nv - 1):
            a, b, c, d = i * nv + j, (i + 1) * nv + j, (i + 1) * nv + j + 1, i * nv + j + 1
            F += [(a, b, c), (a, c, d)]; dono += [a, a]
    bvh = BVHTree.FromPolygons(V, F); dono = np.array(dono)
    C0 = C.ravel().copy(); Q0 = Q.ravel().copy(); P0 = P.reshape(-1, 3)
    P = P.copy()
    for k in range(it):
        M = P.copy(); M[1:-1, 1:-1] = (P[2:, 1:-1] + P[:-2, 1:-1] + P[1:-1, 2:] + P[1:-1, :-2]) / 4
        M[1:-1, -1] = (P[2:, -1] + P[:-2, -1] + 2 * P[1:-1, -2]) / 4; M[1:-1, -1, 0] = 0
        M[1:-1, 0] = (P[2:, 0] + P[:-2, 0] + 2 * P[1:-1, 1]) / 4; M[1:-1, 0, 0] = 0
        P[1:-1] = P[1:-1] + 0.6 * (M[1:-1] - P[1:-1])
        Pl = P.reshape(-1, 3)
        for n in range(len(Pl)):
            h = bvh.find_nearest(mathutils.Vector(Pl[n]))
            if h[0] is not None: Pl[n] = h[0]
        P = Pl.reshape(nu, nv, 3); P[:, 0, 0] = 0; P[:, -1, 0] = 0
    # categorias da superfície original no novo lugar de cada vértice
    Cn = np.empty(nu * nv, object); Qn = np.empty(nu * nv, object)
    for n, p in enumerate(P.reshape(-1, 3)):
        h = bvh.find_nearest(mathutils.Vector(p)); f = h[2]
        # vértice original mais próximo dentre os do triângulo
        tri = F[f]; m = min(tri, key=lambda t: np.sum((P0[t] - p) ** 2))
        Cn[n] = C0[m]; Qn[n] = Q0[m]
    return P, Cn.reshape(nu, nv), Qn.reshape(nu, nv)

def relaxar_capo(P, N, C, it=80):
    """Capô/para-lamas: a grade da casca dobra ali. Relaxa a malha no plano XY e reprojeta Z no mapa liso de topo."""
    f, g = mapa_liso('topo', 2, 14)
    R = (C == 'pintura') & (N[..., 2] > 0.45) & (P[..., 1] < -0.80) & (P[..., 1] > -2.0)
    R[0] = R[-1] = False; R[:, 0] = False
    P = P.copy()
    for _ in range(it):
        M = P.copy(); M[1:-1, 1:-1] = (P[2:, 1:-1] + P[:-2, 1:-1] + P[1:-1, 2:] + P[1:-1, :-2]) / 4
        # coluna da linha central (j = último): vizinho espelhado
        M[1:-1, -1] = (P[2:, -1] + P[:-2, -1] + 2 * P[1:-1, -2]) / 4
        P[R, 0] = M[R, 0]; P[R, 1] = M[R, 1]; P[:, -1, 0] = 0
        z = f(np.stack([P[..., 0], P[..., 1]], -1).reshape(-1, 2)).reshape(P.shape[:2])
        ok = R & ~np.isnan(z) & (g(np.stack([P[..., 0], P[..., 1]], -1).reshape(-1, 2)).reshape(P.shape[:2]) > 0.5)
        P[ok, 2] = z[ok]
    return P

LIM = tuple(float(v) for v in os.environ.get('LIM', '0.006,0.018').split(','))

def amostrar(bvh, CAT, PAI):
    """Projeta cada ponto da casca guia na referência ao longo da normal (raio vindo de fora)."""
    import casca, ajuste
    from medidas import D
    guia = casca.criar_guia(); G = ajuste.grade(guia); N = ajuste.normais(G)
    if np.nanmean(N[..., 0][G[..., 0] > 0.6]) < 0: N = -N
    bpy.data.objects.remove(guia)
    G, N = dobrar(dobrar(G, 0), 1), dobrar(dobrar(N, 0), 1)
    N /= np.linalg.norm(N, axis=2, keepdims=True)
    nu, nv = G.shape[:2]
    P = G.copy(); C = np.full((nu, nv), 'pintura', object); Q = np.full((nu, nv), '', object); ok = np.zeros((nu, nv), bool)
    for i in range(nu):
        for j in range(nv):
            p, n = G[i, j], N[i, j]
            orig = mathutils.Vector(p + n * 0.07); dv = mathutils.Vector(-n); resto = 0.15
            while resto > 0:
                h, nh, f, dist = bvh.ray_cast(orig, dv, resto)
                if h is None: break
                if h.x > 0.88 or h.z > 1.405: orig = h + dv * 0.002; resto -= dist + 0.002; continue
                P[i, j] = h; C[i, j] = CAT[f]; Q[i, j] = PAI[f]; ok[i, j] = True; break
    # sem alvo: herda a categoria do vizinho mais próximo com alvo
    from scipy.ndimage import distance_transform_edt
    _, (ii, jj) = distance_transform_edt(~ok, return_indices=True)
    C = C[ii, jj]; Q = Q[ii, jj]
    C = filtro_maioria(C, 2); Q = filtro_maioria(Q, 2)
    # chapa pintada: usa a casca lisa e só aceita o relevo da referência onde ele é grande (vincos, recortes)
    d = P - G; dist = np.linalg.norm(d, axis=2)
    w = np.clip((dist - LIM[0]) / (LIM[1] - LIM[0]), 0, 1); w = w * w * (3 - 2 * w)
    w = np.where(C == 'pintura', w, 1.0)
    from scipy.ndimage import gaussian_filter
    w = np.maximum(gaussian_filter(w, 2), w if False else 0); w = np.clip(gaussian_filter(w, 1.5), 0, 1)
    w[C != 'pintura'] = 1.0
    P = G + w[..., None] * d
    P = alisar_por_vistas(P, N, C)
    P = relaxar_capo(P, N, C)
    P, C, Q = relaxar_tudo(P, C, Q)
    # remendos lisos onde a referência tem dobras (lábio do capô sobre a grade e base da coluna A)
    x, y, z = P[..., 0], P[..., 1], P[..., 2]
    labio = (((y < -1.62) & (z > 0.64) & (z < 0.80) & (x < 0.38)) | ((y < -1.45) & (z > 0.715) & (z < 0.87) & (x >= 0.38) & (x < 0.84)))
    coluna_a = (y > -1.0) & (y < -0.22) & (z > 0.84) & (z < 1.33) & (x > 0.45) & (x < 0.80)
    P = membrana(P, labio | coluna_a, 600)
    C[labio & ~np.isin(C, ['farol'])] = 'pintura'
    # caixas de roda: marca para remover
    caixa = np.zeros((nu, nv), bool)
    for ye in (D['y_eixo_d'], D['y_eixo_t']):
        caixa |= (G[..., 0] > 0.5) & (np.hypot(G[..., 1] - ye, G[..., 2] - D['z_eixo']) < D['raio_caixa'])
    Q[caixa] = 'caixa'
    P[:, 0, 0] = 0; P[:, -1, 0] = 0; P[0, :, 0] = 0; P[-1, :, 0] = 0
    return P, C, Q

def membrana(P, regiao, it=300):
    """Preenche a região com uma superfície lisa presa à borda (apaga emblemas e letras)."""
    P = P.copy()
    for _ in range(it):
        M = P.copy(); M[1:-1, 1:-1] = (P[2:, 1:-1] + P[:-2, 1:-1] + P[1:-1, 2:] + P[1:-1, :-2]) / 4
        P[regiao] = M[regiao]
    return P

def suavizar(P, it=3, f=0.35, fixo=None):
    """Suavização de Taubin (lambda/mu): tira o facetado da referência sem encolher a forma."""
    for k in range(2 * it):
        f = 0.5 if k % 2 == 0 else -0.53
        M = P.copy()
        M[1:-1, 1:-1] = (P[2:, 1:-1] + P[:-2, 1:-1] + P[1:-1, 2:] + P[1:-1, :-2]) / 4
        novo = P + f * (M - P)
        if fixo is not None: novo[fixo] = P[fixo]
        novo[:, 0, 0] = 0; novo[:, -1, 0] = 0; novo[0, :, 0] = 0; novo[-1, :, 0] = 0; P = novo
    return P

# ---- regiões redesenhadas (diferenças) -------------------------------------
DLO = Poli([(-0.70, 0.93), (-0.45, 1.085), (-0.20, 1.238), (0.0, 1.282), (1.0, 1.287), (1.15, 1.245),
            (1.36, 1.065), (1.30, 1.0), (0.30, 0.958), (-0.70, 0.93)])
VIDRO_TRAS = Poli([(-0.01, 0.995), (0.50, 1.0), (0.47, 1.25), (0.40, 1.295), (-0.01, 1.31)])

def materiais_por_vertice(P, C, Q):
    x, y, z = P[..., 0], P[..., 1], P[..., 2]
    K = C.copy()
    lado = Poli.contains_points(DLO, np.stack([y.ravel(), z.ravel()], 1)).reshape(y.shape) & (x > 0.45)
    jan = lado & np.isin(Q, ['body', 'door_rf_ok', 'door_rr_ok', 'misc']) & (K == 'pintura')
    K[jan] = 'vidro'
    K[lado & (y > 0.295) & (y < 0.395)] = 'plastico'                                     # coluna B preta
    K[lado & (np.abs((y - 1.0) / 0.2 - (1.30 - z) / 0.30) < 0.06) & (y > 0.98) & (y < 1.22)] = 'plastico'   # divisória do vidro fixo
    tras = (Q == 'boot_ok') & Poli.contains_points(VIDRO_TRAS, np.stack([x.ravel(), z.ravel()], 1)).reshape(x.shape) & (y > 1.45)
    K[tras & (K == 'pintura')] = 'vidro'
    # grade superior e entradas inferiores com desenho próprio (colmeia); sem emblema
    frente = y < -1.80
    K[frente & (x < 0.405) & (z > 0.505) & (z < 0.675) & (K != 'farol')] = 'grade'
    K[frente & (K == 'plastico') & (z > 0.2) & (z < 0.47)] = 'grade'
    K[(Q == 'boot_ok') & (x < 0.46) & (z > 0.74) & (z < 0.95) & ~np.isin(K, ['lanterna', 'vidro'])] = 'pintura'   # sem emblema/letreiro
    K[(K == 'neblina')] = 'cromo'
    return K

def construir_casca(P, K, Q, M):
    nu, nv = K.shape
    paineis = {'body', 'bonnet_ok', 'boot_ok', 'bump_front_o', 'bump_rear_ok', 'door_rf_ok', 'door_rr_ok'}
    # juntas: onde a peça pintada muda entre vértices vizinhos -> sulco de 3 mm
    junta = np.zeros((nu, nv), bool)
    for a, b in ((1, 0), (0, 1)):
        q1 = Q[:nu - a, :nv - b]; q2 = Q[a:, b:]
        m = (q1 != q2) & np.isin(q1, list(paineis)) & np.isin(q2, list(paineis)) & (K[:nu - a, :nv - b] == 'pintura') & (K[a:, b:] == 'pintura')
        junta[:nu - a, :nv - b] |= m
    # normal aproximada pela grade para afundar o sulco
    Gu = np.gradient(P, axis=0); Gv = np.gradient(P, axis=1); N = np.cross(Gu, Gv)
    N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-9)
    if np.nanmean(N[..., 0][P[..., 0] > 0.5]) < 0: N = -N
    ordem = ['pintura', 'vidro', 'plastico', 'grade', 'farol', 'lanterna', 'lente', 'cromo', 'junta', 'drl', 'led_t']
    # assinatura de LED: borda inferior do farol (DRL) e contorno externo da lanterna
    Kf = K.copy()
    farol = K == 'farol'; lant = K == 'lanterna'
    borda_f = farol & ~np.roll(farol, 1, axis=1); borda_f[:, 0] = False
    Kf[borda_f] = 'drl'
    borda_l = lant & (~np.roll(lant, 1, 0) | ~np.roll(lant, -1, 0)); Kf[borda_l & (P[..., 2] > 0.70)] = 'led_t'
    Kf[junta] = 'junta'
    bm = bmesh.new(); vs = [[bm.verts.new(P[i, j]) for j in range(nv)] for i in range(nu)]
    idx = []
    for i in range(nu - 1):
        for j in range(nv - 1):
            if 'caixa' in (Q[i, j], Q[i + 1, j], Q[i + 1, j + 1], Q[i, j + 1]): continue
            q = (vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1])
            if len({v.index for v in q}) < 4 and len(set(map(id, q))) < 4: continue
            try: f = bm.faces.new(q)
            except ValueError: continue
            ks = [Kf[i, j], Kf[i + 1, j], Kf[i + 1, j + 1], Kf[i, j + 1]]
            k = 'junta' if 'junta' in ks and ks.count('junta') >= 2 else max(set(ks), key=ks.count)
            f.material_index = ordem.index(k if k in ordem else 'pintura')
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0015)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new('carroceria'); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    for k in ordem: me.materials.append(M[k])
    ob = bpy.data.objects.new('carroceria', me); bpy.context.scene.collection.objects.link(ob)
    mi = ob.modifiers.new('Mirror', 'MIRROR'); mi.use_clip = True; mi.use_mirror_merge = True; mi.merge_threshold = 0.002
    wn = ob.modifiers.new('WeightedNormal', 'WEIGHTED_NORMAL'); wn.weight = 100; wn.keep_sharp = True
    return ob

def no_brick(m, escala=55.0, cor_a=(0.02, 0.02, 0.022), cor_m=(0.11, 0.11, 0.115)):
    """Grade em colmeia/escama: Brick Texture em (x, z) do objeto."""
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    tc = nt.nodes.new('ShaderNodeTexCoord'); sx = nt.nodes.new('ShaderNodeSeparateXYZ'); cx = nt.nodes.new('ShaderNodeCombineXYZ')
    br = nt.nodes.new('ShaderNodeTexBrick'); br.inputs['Scale'].default_value = escala; br.offset = 0.5
    br.inputs['Mortar Size'].default_value = 0.035; br.inputs['Brick Width'].default_value = 0.9; br.inputs['Row Height'].default_value = 0.42
    br.inputs['Color1'].default_value = (*cor_a, 1); br.inputs['Color2'].default_value = (*cor_a, 1); br.inputs['Mortar'].default_value = (*cor_m, 1)
    l = nt.links; l.new(tc.outputs['Object'], sx.inputs[0]); l.new(sx.outputs['X'], cx.inputs['X']); l.new(sx.outputs['Z'], cx.inputs['Y'])
    l.new(cx.outputs[0], br.inputs['Vector']); l.new(br.outputs['Color'], b.inputs['Base Color'])
    bp = nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.6
    l.new(br.outputs['Fac'], bp.inputs['Height']); l.new(bp.outputs['Normal'], b.inputs['Normal'])
    b.inputs['Roughness'].default_value = 0.4

def mats_extra(M, cor):
    P = materiais.principled
    M['pintura'].node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*cor, 1)
    M['grade'] = P('grade', (0.02, 0.02, 0.022), rough=0.4); no_brick(M['grade'])
    M['farol'] = P('farol', (0.55, 0.57, 0.6), rough=0.12, metal=1.0); M['farol'].node_tree.nodes['Principled BSDF'].inputs['Coat Weight'].default_value = 1.0
    M['lanterna'] = P('lanterna', (0.35, 0.01, 0.012), rough=0.08); b = M['lanterna'].node_tree.nodes['Principled BSDF']
    b.inputs['Coat Weight'].default_value = 1.0; b.inputs['Emission Color'].default_value = (1, 0.02, 0.02, 1); b.inputs['Emission Strength'].default_value = 0.6
    M['junta'] = P('junta', (0.01, 0.01, 0.01), rough=0.8)
    M['drl'] = M['led']; M['led_t'] = M['led_vermelho']
    M['vidro'] = P('vidro_escuro', (0.012, 0.014, 0.016), rough=0.02); M['vidro'].node_tree.nodes['Principled BSDF'].inputs['Coat Weight'].default_value = 1.0

def caixas(M):
    """Para-lamas internos: meia-calha cilíndrica preta atrás de cada roda."""
    from medidas import D
    r = D['raio_caixa'] + 0.004
    for ye in (D['y_eixo_d'], D['y_eixo_t']):
        bm = bmesh.new(); ang = np.radians(np.linspace(-25, 205, 40)); xs = (0.52, 0.82)
        cols = [[bm.verts.new((x, ye + r * math.cos(a), D['z_eixo'] + r * math.sin(a))) for a in ang] for x in xs]
        for k in range(len(ang) - 1): bm.faces.new((cols[0][k], cols[0][k + 1], cols[1][k + 1], cols[1][k]))
        me = bpy.data.meshes.new('caixa_roda'); bm.to_mesh(me); bm.free(); me.materials.append(M['plastico'])
        ob = bpy.data.objects.new('caixa_roda', me); bpy.context.scene.collection.objects.link(ob)
        mi = ob.modifiers.new('Mirror', 'MIRROR'); mi.use_bisect_axis[0] = False

def retrovisores(esp, M):
    """Retrovisor próprio: concha arredondada (loft de superelipses) na cor do carro, base preta e vidro."""
    lo, hi = esp.min(0), esp.max(0); print('retrovisor ref', lo.round(3), hi.round(3))
    x0, x1 = 0.80, hi[0]; zc = (lo[2] + hi[2]) / 2; yc = (lo[1] + hi[1]) / 2
    for sx in (1, -1):
        bm = bmesh.new(); aneis = []
        for t in np.linspace(0, 1, 9):
            x = x0 + (x1 - x0) * t
            ry = 0.035 + 0.025 * math.sin(t * math.pi * 0.5); rz = 0.03 + 0.032 * math.sin(t * math.pi * 0.55)
            yo = 0.02 * t
            anel = []
            for a in np.linspace(0, 2 * math.pi, 24, endpoint=False):
                c, s_ = math.cos(a), math.sin(a)
                yy = math.copysign(abs(c) ** 0.6, c) * ry; zz = math.copysign(abs(s_) ** 0.6, s_) * rz
                anel.append(bm.verts.new((sx * x, yc + yo + yy, zc + zz)))
            aneis.append(anel)
        for a_, b_ in zip(aneis[:-1], aneis[1:]):
            for k in range(24): bm.faces.new((a_[k], a_[(k + 1) % 24], b_[(k + 1) % 24], b_[k]))
        bm.faces.new(aneis[-1]); bm.faces.new(aneis[0][::-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new('retrovisor'); bm.to_mesh(me); bm.free()
        me.materials.append(M['pintura']); me.materials.append(M['espelho'])
        for p in me.polygons:
            p.use_smooth = True
            if p.normal.y > 0.8: p.material_index = 1     # face de trás = espelho
        ob = bpy.data.objects.new('retrovisor', me); bpy.context.scene.collection.objects.link(ob)
        ob.modifiers.new('Sub', 'SUBSURF').levels = 2

def montar(cor=(0.38, 0.012, 0.018)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bvh, CAT, PAI, esp = referencia()
    P, C, Q = amostrar(bvh, CAT, PAI)
    P = suavizar(P, 12)
    M = materiais.criar(); mats_extra(M, cor)
    K = materiais_por_vertice(P, C, Q)
    x, y, z = P[..., 0], P[..., 1], P[..., 2]
    emblema = ((y < -1.80) & (x < 0.10) & (z > 0.52) & (z < 0.70)) | ((Q == 'boot_ok') & (x < 0.46) & (z > 0.74) & (z < 0.96) & (K == 'pintura'))
    P = membrana(P, emblema)
    P = suavizar(P, 25, fixo=(K != 'pintura'))
    corpo = construir_casca(P, K, Q, M)
    retrovisores(esp, M)
    caixas(M)
    rodas.construir(M)
    return corpo, M

if __name__ == '__main__':
    saida = sys.argv[sys.argv.index('--') + 1]; os.makedirs(saida, exist_ok=True)
    montar()
    estudio.construir()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(saida, 'carro_loov.blend')))
