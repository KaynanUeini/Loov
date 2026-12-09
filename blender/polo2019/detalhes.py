# Peças de realismo: vidros recuados com borracha, faróis/lanternas com refletor e lente,
# grades com plano de bloqueio, caixas de roda, retrovisores, maçanetas, limpadores, placas,
# aerofólio, escapamento e recortes (boolean preciso só para as aberturas).
import bpy, bmesh, math
import numpy as np
from mathutils import Vector
from paineis import grade_painel, malha_grade, linha_uv
from linhas import arco, Yd, Yt, zc, Ra
from medidas import D

def col(nome):
    c = bpy.data.collections.get(nome)
    if not c:
        c = bpy.data.collections.new(nome); bpy.context.scene.collection.children.link(c)
    return c

def ligar(ob, colecao):
    for c in ob.users_collection: c.objects.unlink(ob)
    col(colecao).objects.link(ob)

def espelho(ob, merge=True):
    m = ob.modifiers.new('Mirror', 'MIRROR'); m.use_axis = (True, False, False)
    m.use_clip = merge; m.use_mirror_merge = merge; m.merge_threshold = 0.0008
    return m

def grade3d(S, spec):
    uv = grade_painel(S, spec)
    P = S.P(uv[..., 0], uv[..., 1]); N = S.Nrm(uv[..., 0], uv[..., 1])
    return uv, P, N

def contorno(G):
    """Laço da borda de uma grade (n, m, k): B, R, T invertido, L invertido."""
    n, m = G.shape[:2]
    return np.concatenate([G[:, 0], G[-1, 1:], G[-2::-1, -1], G[0, -2:0:-1]])

def contorno_centro(G):
    """Para peças no centro (L em x=0): caminho B, R, T invertido + espelho -> laço completo."""
    meio = np.concatenate([G[:, 0], G[-1, 1:], G[-2::-1, -1]])
    esp = meio[::-1].copy(); esp[:, 0] *= -1
    return np.concatenate([meio, esp[1:-1]])

def obj_malha(nome, verts, faces, mat=None, suave=True):
    me = bpy.data.meshes.new(nome); me.from_pydata([tuple(v) for v in verts], [], faces)
    me.validate(); ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    if mat: me.materials.append(mat)
    for p in me.polygons: p.use_smooth = suave
    return ob

def faces_grade(n, m, base=0):
    return [(base + i * m + j, base + (i + 1) * m + j, base + (i + 1) * m + j + 1, base + i * m + j + 1)
            for i in range(n - 1) for j in range(m - 1)]

def curva_tubo(nome, laços, raio, mat, fechado=True):
    cu = bpy.data.curves.new(nome, 'CURVE'); cu.dimensions = '3D'
    cu.bevel_depth = raio; cu.bevel_resolution = 3; cu.use_fill_caps = True
    for pts in laços:
        sp = cu.splines.new('POLY'); sp.points.add(len(pts) - 1)
        for p, q in zip(sp.points, pts): p.co = (*q, 1)
        sp.use_cyclic_u = fechado
    ob = bpy.data.objects.new(nome, cu); bpy.context.scene.collection.objects.link(ob)
    cu.materials.append(mat); return ob

def borracha_da_borda(nome, ob_vidro, raio, mat):
    """Duplica a borda do vidro e converte em Curve com bevel (borracha de vedação)."""
    dg = bpy.context.evaluated_depsgraph_get()
    me = ob_vidro.evaluated_get(dg).to_mesh()
    bm = bmesh.new(); bm.from_mesh(me); ob_vidro.evaluated_get(dg).to_mesh_clear()
    borda = [e for e in bm.edges if e.is_boundary]
    bm2 = bmesh.new(); mapa = {}
    for e in borda:
        vs = []
        for v in e.verts:
            if v.index not in mapa: mapa[v.index] = bm2.verts.new(v.co + v.normal * 0.0015)
            vs.append(mapa[v.index])
        bm2.edges.new(vs)
    me2 = bpy.data.meshes.new(nome); bm2.to_mesh(me2); bm.free(); bm2.free()
    ob = bpy.data.objects.new(nome, me2); bpy.context.scene.collection.objects.link(ob)
    with bpy.context.temp_override(active_object=ob, selected_objects=[ob], selected_editable_objects=[ob], object=ob):
        bpy.ops.object.convert(target='CURVE')
    ob.data.bevel_depth = raio; ob.data.bevel_resolution = 2
    ob.data.materials.clear(); ob.data.materials.append(mat)
    return ob

def prisma(nome, laço, normais, fora=0.03, dentro=0.035):
    """Cortador fechado (manifold): o contorno extrudado ao longo da normal (só para recortar aberturas)."""
    k = len(laço)
    bm = bmesh.new()
    cima = [bm.verts.new(p) for p in laço + normais * fora]
    baixo = [bm.verts.new(p) for p in laço - normais * dentro]
    for i in range(k):
        j = (i + 1) % k
        bm.faces.new((cima[i], cima[j], baixo[j], baixo[i]))
    bm.faces.new(cima); bm.faces.new(baixo[::-1])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], quad_method='BEAUTY', ngon_method='EAR_CLIP')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    ob.display_type = 'WIRE'; ob.hide_render = True
    return ob

CORTES = {}   # painel -> lista de cortadores

def cortador(nome, P, N, alvos, centro=False, **kw):
    if centro:
        laço = contorno_centro(P); nl = contorno_centro(N)
        obs = [prisma(nome, laço, nl, **kw)]
    else:
        laço = contorno(P); nl = contorno(N)
        a = prisma(nome, laço, nl, **kw)
        e = laço.copy(); e[:, 0] *= -1; en = nl.copy(); en[:, 0] *= -1
        b = prisma(nome + '.esq', e[::-1], en[::-1], **kw)
        obs = [a, b]
    for o in obs:
        ligar(o, 'Recortes')
        for a in alvos: CORTES.setdefault(a, []).append(o)
    return obs

def aplicar_cortes(paineis):
    for nome, cs in CORTES.items():
        ob = paineis.get(nome)
        if not ob: continue
        c = bpy.data.collections.new('corte_' + nome)
        for o in cs: c.objects.link(o)
        b = ob.modifiers.new('Recorte', 'BOOLEAN'); b.operation = 'DIFFERENCE'
        b.operand_type = 'COLLECTION'; b.collection = c; b.solver = 'FLOAT'; b.double_threshold = 1e-6

# ---------------------------------------------------------------- vidros
def vidro(S, nome, spec, M, recuo=0.006, centro=False, cortar=None):
    uv, P, N = grade3d(S, spec)
    if cortar: cortador('corte_' + nome, P, N, cortar, centro=centro, fora=0.03, dentro=0.03)
    Q = P - N * recuo
    if centro: Q[:, :, 0][np.abs(P[:, :, 0]) < 1e-4] = 0  # L no centro
    n, m = Q.shape[:2]
    ob = obj_malha(nome, Q.reshape(-1, 3), faces_grade(n, m), M['vidro'])
    espelho(ob, merge=centro)
    w = ob.modifiers.new('WeightedNormal', 'WEIGHTED_NORMAL'); w.weight = 100; w.keep_sharp = True
    ligar(ob, 'Vidros')
    b = borracha_da_borda('borracha_' + nome, ob, 0.0055, M['borracha']); ligar(b, 'Vidros')
    return ob

def vidros(S, M, paineis):
    from linhas import PAINEIS
    # para-brisa: usa a mesma área do painel guia
    pb = paineis.pop('para_brisa'); bpy.data.objects.remove(pb)
    vidro(S, 'vidro_para_brisa', PAINEIS['para_brisa'], M, centro=True)
    vidro(S, 'vidro_porta_d', dict(B=[('iso', -0.66, 7.15), ('iso', 0.13, 7.15)], T=[('iso', -0.70, 8.7), ('iso', 0.13, 8.7)],
          L=[('iso', -0.66, 7.15), ('iso', -0.70, 8.7)], R=[('iso', 0.13, 7.15), ('iso', 0.13, 8.7)], n=16, m=5), M,
          cortar=['lateral_superior'])
    vidro(S, 'vidro_porta_t', dict(B=[('iso', 0.25, 7.15), ('iso', 1.10, 7.15)], T=[('iso', 0.25, 8.7), ('iso', 0.96, 8.7)],
          L=[('iso', 0.25, 7.15), ('iso', 0.25, 8.7)], R=[('iso', 1.10, 7.15), ('iso', 1.03, 7.9), ('iso', 0.96, 8.7)], n=14, m=5), M,
          cortar=['lateral_superior'])
    vidro(S, 'vidro_traseiro', dict(B=[('r', 0, 1.085), ('r', 0.30, 1.083), ('r', 0.47, 1.08)],
          T=[('r', 0, 1.335), ('r', 0.25, 1.325), ('r', 0.38, 1.305)],
          L=[('r', 0, 1.085), ('r', 0, 1.335)], R=[('r', 0.47, 1.08), ('r', 0.45, 1.20), ('r', 0.38, 1.305)], n=10, m=8), M,
          centro=True, cortar=['tampa_traseira'])
    # coluna B: aplique preto brilhante entre as portas
    uv, P, N = grade3d(S, dict(B=[('iso', 0.135, 7.05), ('iso', 0.245, 7.05)], T=[('iso', 0.135, 8.78), ('iso', 0.245, 8.78)],
                              L=[('iso', 0.135, 7.05), ('iso', 0.135, 8.78)], R=[('iso', 0.245, 7.05), ('iso', 0.245, 8.78)], n=4, m=6))
    Q = P + N * 0.0015
    ob = obj_malha('coluna_b', Q.reshape(-1, 3), faces_grade(*Q.shape[:2]), M['plastico_brilho']); espelho(ob, False)
    s = ob.modifiers.new('Solidify', 'SOLIDIFY'); s.thickness = 0.003; s.offset = -1
    ob.modifiers.new('Subdivision', 'SUBSURF').levels = 1

# ---------------------------------------------------------------- faróis e lanternas
def luminaria(S, nome, spec, M, alvos, prof=0.06, lente='lente', interno='refletor', led='led', n_proj=2):
    uv, P, N = grade3d(S, spec)
    cortador('corte_' + nome, P, N, alvos, fora=0.03, dentro=0.035)
    n, m = P.shape[:2]
    # lente externa (vidro refrativo) levemente recuada
    L = P - N * 0.0015
    lob = obj_malha(nome + '_lente', L.reshape(-1, 3), faces_grade(n, m), M[lente]); espelho(lob, False)
    lob.modifiers.new('Solidify', 'SOLIDIFY').thickness = 0.003
    # cavidade: fundo (refletor) + paredes ligando a borda da lente ao fundo
    c = P.reshape(-1, 3).mean(0)
    borda = contorno(P - N * 0.003); nb = contorno(N)
    fundo = (P - N * prof); fundo = c + (fundo - c) * 0.92 - contorno(N).mean(0) * 0
    fb = contorno(fundo)
    k = len(borda)
    vs = list(fundo.reshape(-1, 3)) + list(borda) + list(fb)
    faces = faces_grade(n, m)
    o1 = n * m; o2 = o1 + k
    faces += [(o1 + i, o2 + i, o2 + (i + 1) % k, o1 + (i + 1) % k) for i in range(k)]
    hob = obj_malha(nome + '_carcaca', vs, faces, M[interno]); espelho(hob, False)
    bm = bmesh.new(); bm.from_mesh(hob.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(hob.data); bm.free()
    # faixa de LED (DRL) ao longo da borda de baixo, por dentro da lente
    base = P[:, 0] * 0.75 + P[:, 1] * 0.25 - N[:, 0] * 0.012
    base = P[:, int(m * 0.22)] - N[:, int(m * 0.22)] * 0.012
    led_ob = curva_tubo(nome + '_led', [base[1:-1]], 0.0028, M[led], fechado=False); espelho(led_ob, False)
    # projetores (lentes redondas sobre o refletor)
    objs = [lob, hob, led_ob]
    for t in range(n_proj):
        i = int(n * (0.30 + 0.35 * t)); j = int(m * 0.6)
        p = P[i, j] - N[i, j] * 0.03; r = 0.022
        bpy.ops.mesh.primitive_uv_sphere_add(radius=r, segments=24, ring_count=12, location=p)
        e = bpy.context.active_object; e.name = f'{nome}_projetor{t}'; e.scale = (1, 1, 1)
        e.data.materials.append(M['lente']); espelho(e, False)
        for pl in e.data.polygons: pl.use_smooth = True
        bpy.ops.mesh.primitive_torus_add(major_radius=r * 1.15, minor_radius=0.004, location=p)
        a = bpy.context.active_object; a.name = f'{nome}_aro{t}'
        a.rotation_euler = Vector(N[i, j]).to_track_quat('Z', 'Y').to_euler()
        a.data.materials.append(M['cromo']); espelho(a, False)
        for pl in a.data.polygons: pl.use_smooth = True
        objs += [e, a]
    moldura = curva_tubo(nome + '_moldura', [contorno(P + N * 0.0005)], 0.0045, M['plastico_brilho']); espelho(moldura, False)
    for o in objs + [moldura]: ligar(o, 'Luzes')

FAROL = dict(B=[('f', 0.41, 0.752), ('f', 0.62, 0.758), ('s', -1.84, 0.772), ('s', -1.71, 0.805)],
             T=[('f', 0.41, 0.825), ('f', 0.62, 0.838), ('s', -1.82, 0.848), ('s', -1.67, 0.853)],
             L=[('f', 0.41, 0.752), ('f', 0.41, 0.825)], R=[('s', -1.71, 0.805), ('s', -1.67, 0.853)], n=18, m=7)
LANTERNA = dict(B=[('s', 1.86, 0.94), ('s', 1.92, 0.90), ('r', 0.60, 0.905), ('r', 0.36, 0.935)],
                T=[('s', 1.80, 1.03), ('s', 1.88, 1.035), ('r', 0.60, 1.04), ('r', 0.36, 1.02)],
                L=[('s', 1.86, 0.94), ('s', 1.80, 1.03)], R=[('r', 0.36, 0.935), ('r', 0.36, 1.02)], n=18, m=6)

# ---------------------------------------------------------------- grades
def grade_abertura(S, nome, spec, M, alvos, centro=True, prof=0.045, tipo='colmeia'):
    uv, P, N = grade3d(S, spec)
    cortador('corte_' + nome, P, N, alvos, centro=centro, fora=0.03, dentro=0.03)
    n, m = P.shape[:2]
    # plano de bloqueio preto absoluto atrás
    Bq = P - N * prof
    if centro: Bq[0, :, 0] = 0
    b = obj_malha(nome + '_bloqueio', Bq.reshape(-1, 3), faces_grade(n, m), M['bloqueio']); espelho(b, centro)
    # paredes da abertura (do contorno até o bloqueio)
    laço = contorno(P - N * 0.002); fundo = contorno(Bq); k = len(laço)
    faces = [(i, (i + 1) % k, k + (i + 1) % k, k + i) for i in range(k)]
    if centro:  # não fecha a parede no plano de simetria
        idx = [i for i in range(k) if not (abs(laço[i][0]) < 1e-4 and abs(laço[(i + 1) % k][0]) < 1e-4)]
        faces = [faces[i] for i in idx]
    w = obj_malha(nome + '_parede', list(laço) + list(fundo), faces, M['plastico']); espelho(w, centro)
    objs = [b, w]
    if tipo == 'colmeia':
        # malha da grade: inset individual em cada quad e remoção do miolo -> treliça
        Gm = P - N * 0.014
        if centro: Gm[0, :, 0] = 0
        g = obj_malha(nome + '_grade', Gm.reshape(-1, 3), faces_grade(n, m), M['plastico_brilho'])
        bm = bmesh.new(); bm.from_mesh(g.data)
        r = bmesh.ops.inset_individual(bm, faces=bm.faces[:], thickness=0.0045, use_even_offset=True)
        miolo = [f for f in bm.faces if f not in set(r['faces'])]
        bmesh.ops.delete(bm, geom=miolo, context='FACES')
        bm.to_mesh(g.data); bm.free()
        s = g.modifiers.new('Solidify', 'SOLIDIFY'); s.thickness = 0.008; s.offset = 0
        espelho(g, centro); g.modifiers.move(len(g.modifiers) - 1, 0)
        objs.append(g)
    else:
        # lâminas horizontais
        for j in range(1, m - 1):
            linha = P[:, j] - N[:, j] * 0.012
            if centro: linha = np.concatenate([linha[::-1] * [-1, 1, 1], linha[1:]])
            objs.append(curva_tubo(f'{nome}_lamina{j}', [linha], 0.0035, M['plastico_brilho'], fechado=False))
        topo = P[:, -1] - N[:, -1] * 0.004
        if centro: topo = np.concatenate([topo[::-1] * [-1, 1, 1], topo[1:]])
        objs.append(curva_tubo(nome + '_friso', [topo], 0.003, M['cromo'], fechado=False))
    for o in objs: ligar(o, 'Grades')
    return P, N

GRADE_SUP = dict(B=[('f', 0, 0.752), ('f', 0.30, 0.753), ('f', 0.396, 0.755)], T=[('f', 0, 0.816), ('f', 0.30, 0.819), ('f', 0.396, 0.821)],
                 L=[('f', 0, 0.752), ('f', 0, 0.816)], R=[('f', 0.396, 0.755), ('f', 0.396, 0.821)], n=10, m=7)
GRADE_INF = dict(B=[('f', 0, 0.29), ('f', 0.50, 0.295)], T=[('f', 0, 0.55), ('f', 0.42, 0.55)],
                 L=[('f', 0, 0.29), ('f', 0, 0.55)], R=[('f', 0.50, 0.295), ('f', 0.42, 0.55)], n=18, m=10)
TOMADA_LAT = dict(B=[('f', 0.545, 0.33), ('f', 0.64, 0.34)], T=[('f', 0.50, 0.50), ('f', 0.61, 0.51)],
                  L=[('f', 0.545, 0.33), ('f', 0.50, 0.50)], R=[('f', 0.64, 0.34), ('f', 0.61, 0.51)], n=5, m=6)

# ---------------------------------------------------------------- caixas de roda, assoalho, bloqueio interno
def caixas_de_roda(M):
    objs = []
    for nome, Y in (('caixa_d', Yd), ('caixa_t', Yt)):
        angs = np.radians(np.linspace(-30, 210, 49)); r = Ra + 0.004
        xs = [0.50, 0.70, 0.80, 0.875]
        vs = []
        for x in xs:
            for a in angs: vs.append((x, Y + r * math.cos(a), zc + r * math.sin(a)))
        na = len(angs); faces = [(i * na + j, i * na + j + 1, (i + 1) * na + j + 1, (i + 1) * na + j) for i in range(len(xs) - 1) for j in range(na - 1)]
        # parede interna (meia lua) em x = 0.50
        c = len(vs); vs.append((0.50, Y, zc - 0.05))
        faces += [(c, j + 1, j) for j in range(na - 1)]
        ob = obj_malha(nome, vs, faces, M['plastico']); espelho(ob, False)
        bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(ob.data); bm.free()
        objs.append(ob); ligar(ob, 'Estrutura')
        # cortador cilíndrico (abre a caixa no bloqueio interno)
        bpy.ops.mesh.primitive_cylinder_add(radius=Ra + 0.002, depth=2.2, location=(0, Y, zc), rotation=(0, math.pi / 2, 0), vertices=64)
        cc = bpy.context.active_object; cc.name = 'corte_' + nome; cc.display_type = 'WIRE'; cc.hide_render = True
        ligar(cc, 'Recortes'); CORTES.setdefault('bloqueio_interno', []).append(cc)
    return objs

def assoalho(S, M):
    uv = np.stack(np.meshgrid(np.linspace(0, 1, 40), np.linspace(0, 2 / 11, 4), indexing='ij'), -1)
    P = S.P(uv[..., 0], uv[..., 1]) - S.Nrm(uv[..., 0], uv[..., 1]) * 0.003
    P[:, 0, 0] = 0; P[0, :, 0] = 0; P[-1, :, 0] = 0
    ob = obj_malha('assoalho', P.reshape(-1, 3), faces_grade(40, 4), M['bloqueio']); espelho(ob, True); ligar(ob, 'Estrutura')

def bloqueio_interno(guia, M):
    """Cópia da casca 15 mm para dentro, preto fosco: o carro nunca parece oco pelas frestas."""
    ob = bpy.data.objects.new('bloqueio_interno', guia.data.copy()); bpy.context.scene.collection.objects.link(ob)
    espelho(ob, True)
    ob.modifiers.new('Subdivision', 'SUBSURF').levels = 2
    d = ob.modifiers.new('Recuo', 'DISPLACE'); d.strength = -0.015; d.mid_level = 0
    ob.data.materials.clear(); ob.data.materials.append(M['bloqueio'])
    CORTES.setdefault('bloqueio_interno', [])
    ligar(ob, 'Estrutura'); return ob

# ---------------------------------------------------------------- retrovisores (loft de seções)
def loft(nome, secoes, mat, fechar=True):
    k = len(secoes[0]); vs = [p for s in secoes for p in s]; ns = len(secoes)
    faces = [(i * k + j, i * k + (j + 1) % k, (i + 1) * k + (j + 1) % k, (i + 1) * k + j) for i in range(ns - 1) for j in range(k)]
    if fechar:
        for s_i, rev in ((0, True), (ns - 1, False)):
            c = len(vs); vs.append(tuple(np.mean(secoes[s_i], 0)))
            faces += [((c, s_i * k + (j + 1) % k, s_i * k + j) if rev else (c, s_i * k + j, s_i * k + (j + 1) % k)) for j in range(k)]
    ob = obj_malha(nome, vs, faces, mat)
    bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(ob.data); bm.free()
    return ob

def superelipse_yz(cy, cz, ry, rz, x, n=2.6, k=20, rot=0.0):
    pts = []
    for t in np.linspace(0, 2 * math.pi, k, endpoint=False):
        c, s = math.cos(t), math.sin(t)
        y = ry * np.sign(c) * abs(c) ** (2 / n); z = rz * np.sign(s) * abs(s) ** (2 / n)
        y, z = y * math.cos(rot) - z * math.sin(rot), y * math.sin(rot) + z * math.cos(rot)
        pts.append((x, cy + y, cz + z))
    return pts

def retrovisores(S, M):
    base = S.P(*S.ancora(('iso', -0.60, 7.4)))
    x0 = base[0] - 0.01
    secs = []
    perfil = [(0.00, 0.035, 0.030), (0.03, 0.050, 0.050), (0.07, 0.068, 0.062), (0.12, 0.074, 0.066), (0.16, 0.070, 0.062), (0.178, 0.050, 0.046), (0.184, 0.020, 0.020)]
    for dx, ry, rz in perfil:
        secs.append(superelipse_yz(base[1] + 0.03 + dx * 0.15, base[2] + 0.085 + dx * 0.06, ry, rz, x0 + 0.03 + dx, n=2.8))
    cap = loft('retrovisor_capa', secs, M['pintura']); espelho(cap, False)
    cap.modifiers.new('Subdivision', 'SUBSURF').levels = 2
    # espelho (vidro) na face de trás
    p = np.array(secs[3]).mean(0)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(x0 + 0.12, base[1] + 0.03 + 0.12 * 0.15 + 0.071, base[2] + 0.085 + 0.12 * 0.06))
    e = bpy.context.active_object; e.name = 'retrovisor_espelho'; e.rotation_euler = (-math.pi / 2, 0, 0)
    from mathutils import Matrix
    e.data.transform(Matrix.Diagonal((0.13, 0.1, 1, 1)))
    e.data.materials.append(M['espelho']); espelho(e, False)
    # braço / base preta
    braco = [superelipse_yz(base[1] + 0.02, base[2] + 0.03 + t * 0.05, 0.045 - t * 0.012, 0.02, x0 - 0.01 + t * 0.05, n=3) for t in np.linspace(0, 1, 4)]
    b = loft('retrovisor_base', braco, M['plastico']); espelho(b, False); b.modifiers.new('Subdivision', 'SUBSURF').levels = 1
    # pisca na capa (faixa âmbar embaixo)
    for o in (cap, e, b): ligar(o, 'Acessorios')

def macanetas(S, M):
    for nome, y0, y1 in (('macaneta_d', -0.01, 0.13), ('macaneta_t', 0.95, 1.09)):
        secs = []
        for t in np.linspace(0, 1, 9):
            y = y0 + (y1 - y0) * t
            uv = S.ancora(('s', y, 0.862)); p = S.P(*uv); nn = S.Nrm(*uv)
            sal = 0.016 * math.sin(math.pi * t) ** 0.6 + 0.002
            alt = 0.012 + 0.010 * math.sin(math.pi * t) ** 0.5
            sec = []
            for a in np.linspace(0, 2 * math.pi, 12, endpoint=False):
                off = (math.cos(a) * 0.5 + 0.5) * sal - 0.004
                sec.append(tuple(p + nn * off + np.array([0, 0, 1]) * math.sin(a) * alt))
            secs.append(sec)
        ob = loft(nome, secs, M['pintura']); espelho(ob, False); ob.modifiers.new('Subdivision', 'SUBSURF').levels = 2
        ligar(ob, 'Acessorios')

def limpadores(S, M):
    from linhas import PAINEIS
    uv = grade_painel(S, PAINEIS['para_brisa'])
    j = 2
    linha = S.P(uv[:, j, 0], uv[:, j, 1]) + S.Nrm(uv[:, j, 0], uv[:, j, 1]) * 0.012
    full = np.concatenate([linha[::-1] * [-1, 1, 1], linha[1:]])
    xs = full[:, 0]
    for nome, a, b, piv in (('limpador_esq', -0.60, -0.02, -0.30), ('limpador_dir', 0.04, 0.52, 0.30)):
        sel = full[(xs >= a) & (xs <= b)]
        lam = curva_tubo(nome + '_palheta', [sel], 0.006, M['borracha'], fechado=False)
        meio = sel[len(sel) // 2] + np.array([0, -0.004, 0.006])
        pv = S.P(*S.ancora(('iso', -0.76, 10.2))); pv = np.array([piv, pv[1] - 0.01, pv[2] + 0.012])
        braco = curva_tubo(nome + '_braco', [[pv, (pv + meio) / 2 + np.array([0, 0, 0.012]), meio]], 0.0045, M['plastico'], fechado=False)
        for o in (lam, braco): ligar(o, 'Acessorios')

def placa(S, M, nome, ancora, vista):
    uv = S.ancora(ancora); p = S.P(*uv); nn = S.Nrm(*uv)
    if vista == 'f': p = np.array([0, p[1] - 0.012, p[2]]); rot = (math.pi / 2, 0, 0)
    else: p = p + nn * 0.006; p[0] = 0; rot = (math.pi / 2, 0, math.pi)
    bpy.ops.mesh.primitive_plane_add(size=1, location=p, rotation=rot)
    pl = bpy.context.active_object; pl.name = nome
    from mathutils import Matrix
    pl.data.transform(Matrix.Diagonal((0.40, 0.13, 1, 1)))
    bm = bmesh.new(); bm.from_mesh(pl.data)
    bmesh.ops.bevel(bm, geom=[v for v in bm.verts], offset=0.04, segments=4, affect='VERTICES')
    bm.to_mesh(pl.data); bm.free()
    pl.data.materials.append(M['placa']); s = pl.modifiers.new('Solidify', 'SOLIDIFY'); s.thickness = 0.002
    # faixa azul e texto (placa Mercosul fictícia)
    sgn = -1 if vista == 'f' else 1
    bpy.ops.mesh.primitive_plane_add(size=1, location=(p[0], p[1] + sgn * 0.0012, p[2] + 0.047), rotation=rot)
    fx = bpy.context.active_object; fx.name = nome + '_faixa'; fx.data.transform(Matrix.Diagonal((0.392, 0.032, 1, 1))); fx.data.materials.append(M['placa_azul'])
    cu = bpy.data.curves.new(nome + '_texto', 'FONT'); cu.body = 'LOV2A19'; cu.size = 0.075; cu.align_x = 'CENTER'; cu.align_y = 'CENTER'
    cu.extrude = 0.0008
    tx = bpy.data.objects.new(nome + '_texto', cu); bpy.context.scene.collection.objects.link(tx)
    tx.location = (p[0], p[1] + sgn * 0.0015, p[2] - 0.012); tx.rotation_euler = rot
    cu.materials.append(M['placa_texto'])
    for o in (pl, fx, tx): ligar(o, 'Acessorios')

def aerofolio(S, M):
    from linhas import TETO_TRAS
    uv = linha_uv(S, TETO_TRAS, 12)
    P = S.P(uv[:, 0], uv[:, 1])
    secs = []
    for p in P:
        sec = [(0.0, 0.0), (-0.07, 0.006), (-0.02, 0.028), (0.06, 0.03), (0.12, 0.018), (0.135, 0.004), (0.10, -0.012), (0.02, -0.01)]
        secs.append([(p[0], p[1] + dy, p[2] + dz) for dy, dz in sec])
    secs[0] = [(0.0, y, z) for _, y, z in secs[0]]
    ob = loft('aerofolio', secs, M['pintura'], fechar=False)
    # fecha a ponta externa
    espelho(ob, True); ob.modifiers.new('Subdivision', 'SUBSURF').levels = 2
    # brake light
    p = P[0]
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, p[1] + 0.12, p[2] - 0.004))
    bl = bpy.context.active_object; bl.name = 'brake_light'; bl.data.transform(__import__('mathutils').Matrix.Diagonal((0.22, 0.012, 0.008, 1))); bl.data.materials.append(M['led_vermelho'])
    for o in (ob, bl): ligar(o, 'Acessorios')

def escapamento(M):
    bpy.ops.mesh.primitive_cylinder_add(radius=0.03, depth=0.22, location=(-0.42, 1.92, 0.22), rotation=(math.pi / 2, 0, 0), vertices=32)
    e = bpy.context.active_object; e.name = 'escapamento'; e.data.materials.append(M['cromo'])
    bm = bmesh.new(); bm.from_mesh(e.data)
    tampa = [f for f in bm.faces if len(f.verts) > 4]
    bmesh.ops.delete(bm, geom=tampa, context='FACES'); bm.to_mesh(e.data); bm.free()
    s = e.modifiers.new('Solidify', 'SOLIDIFY'); s.thickness = 0.003
    ligar(e, 'Acessorios')

def refletores(S, M):
    uv, P, N = grade3d(S, dict(B=[('r', 0.52, 0.405), ('r', 0.66, 0.41)], T=[('r', 0.52, 0.43), ('r', 0.66, 0.435)],
                              L=[('r', 0.52, 0.405), ('r', 0.52, 0.43)], R=[('r', 0.66, 0.41), ('r', 0.66, 0.435)], n=5, m=3))
    Q = P + N * 0.002
    ob = obj_malha('refletor_traseiro', Q.reshape(-1, 3), faces_grade(*Q.shape[:2]), M['lente_vermelha']); espelho(ob, False)
    ob.modifiers.new('Solidify', 'SOLIDIFY').thickness = 0.004
    ligar(ob, 'Luzes')

def construir(S, guia, M, paineis):
    vidros(S, M, paineis)
    luminaria(S, 'farol', FAROL, M, ['para_choque_d', 'para_lama', 'bloqueio_interno'])
    luminaria(S, 'lanterna', LANTERNA, M, ['tampa_traseira', 'lateral_traseira', 'bloqueio_interno'], prof=0.05,
              lente='lente_vermelha', interno='lanterna_interna', led='led_vermelho', n_proj=0)
    grade_abertura(S, 'grade_superior', GRADE_SUP, M, ['para_choque_d', 'bloqueio_interno'], tipo='laminas', prof=0.05)
    grade_abertura(S, 'grade_inferior', GRADE_INF, M, ['para_choque_d', 'bloqueio_interno'], tipo='colmeia', prof=0.06)
    grade_abertura(S, 'tomada_lateral', TOMADA_LAT, M, ['para_choque_d', 'bloqueio_interno'], centro=False, tipo='laminas', prof=0.04)
    caixas_de_roda(M); assoalho(S, M)
    paineis['bloqueio_interno'] = bloqueio_interno(guia, M)
    retrovisores(S, M); macanetas(S, M); limpadores(S, M)
    placa(S, M, 'placa_dianteira', ('f', 0, 0.415), 'f')
    placa(S, M, 'placa_traseira', ('r', 0, 0.74), 'r')
    aerofolio(S, M); escapamento(M); refletores(S, M)
    aplicar_cortes(paineis)
