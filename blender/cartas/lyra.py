# Lyra: o hatch compacto das Cartas (carta Comum, branco e azul safira). Monta o
# carro_loov.blend a partir do modelo de base "HB20 2024" de GARAGISTA (Sketchfab,
# CC BY 4.0: uso comercial e versões modificadas permitidos com crédito, que fica na
# página /creditos), com mudanças pra virar um carro nosso:
#  - sem os emblemas da marca (frente e tampa traseira) e sem o letreiro do modelo na
#    tampa; entra o nome LYRA em relevo no lugar e no tamanho do letreiro original;
#  - sem placas (frente e trás);
#  - desenho nosso pra não ficar igual ao carro real: rodas grafite e lanternas fumê
#    (carroceria toda na cor);
#  - materiais das Cartas (pintura trocável, vidro fumê, lentes, rodas) e nomes neutros.
# O modelo vem em USDZ, com um material por papel (pintura, cromo, vidro...), mas o
# "vidro" também é usado no preto brilhante da grade e dos para-choques: o papel de
# cada face sai do material e da posição.
# Eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso: blender -b -P lyra.py -- <modelo.usdz> <pasta de saída>  → <saída>/carro_loov.blend
# Showroom 3D: gltfpack sem simplificar e com normais de 12 bits (-cc -tr -vtf -vn 12),
# senão o vidro curvo perde a suavidade
import sys, os, math
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh
import numpy as np
from mathutils import Vector, Matrix
import materiais, estudio
from carro_loov import mats_extra

USDZ, SAIDA = sys.argv[sys.argv.index('--') + 1:][:2]
os.makedirs(SAIDA, exist_ok=True)
COMPRIMENTO = 4.015                                    # m (medida pública do hatch)
FONTE = '/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf'

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=USDZ)
sc = bpy.context.scene
malhas = [o for o in bpy.data.objects if o.type == 'MESH']

# ── peças soltas, transformação aplicada ─────────────────────────────────────────────────
for o in malhas:
    mw = o.matrix_world.copy(); o.parent = None
    if o.data.users > 1: o.data = o.data.copy()
    o.data.transform(mw); o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o, do_unlink=True)

# ── comprimento real, centro no meio, pneus no chão (a frente já vem em -y) ─────────────
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
esc = COMPRIMENTO / (P[:, 1].max() - P[:, 1].min())
cx = (P[:, 0].max() + P[:, 0].min()) / 2
cy = (P[:, 1].max() + P[:, 1].min()) / 2
for o in malhas: o.data.transform(Matrix.Scale(esc, 4) @ Matrix.Translation((-cx, -cy, -P[:, 2].min())))

# ── materiais das Cartas ────────────────────────────────────────────────────────────────
M = materiais.criar(); mats_extra(M, (0.80, 0.80, 0.78))
Pr = materiais.principled
M['interno'] = Pr('interno', (0.035, 0.035, 0.037), 0.6)
# vidro: os vidros laterais deste modelo são bem retos e espelhavam o chão claro do
# estúdio em manchas brancas; um pouco de rugosidade e menos brilho deixam o fumê limpo
bv = M['vidro'].node_tree.nodes['Principled BSDF']
bv.inputs['Roughness'].default_value = 0.15; bv.inputs['Coat Weight'].default_value = 0.0
bv.inputs['Specular IOR Level'].default_value = 0.12
M['roda'] = Pr('roda_grafite', (0.10, 0.10, 0.11), 0.28, metal=1.0)       # rodas grafite (o original é prata)
M['lente_vermelha'] = Pr('lente_fume', (0.045, 0.003, 0.004), 0.05, ior=1.5, coat=1.0)   # lanternas fumê

# letreiro do modelo na tampa (lado direito, olhando de trás): a caixa dele dá o lugar
# e o tamanho do nome LYRA
LETREIRO = lambda c: 0.30 < c.x < 0.65 and c.y > 1.70 and 0.66 < c.z < 0.82
EMBLEMA_T = lambda c: abs(c.x) < 0.13 and c.y > 1.70 and 0.74 < c.z < 0.94
EMBLEMA_F = lambda c: abs(c.x) < 0.13 and c.y < -1.85 and 0.56 < c.z < 0.74
PLACA = lambda c: abs(c.x) < 0.16 and abs(c.y) > 1.88 and 0.34 < c.z < 0.60
letreiro = []

def papel(mat, c):
    if mat == 'chrome':
        if EMBLEMA_F(c) or EMBLEMA_T(c): return None                  # emblemas da marca: saem
        if LETREIRO(c): letreiro.append(c.copy()); return None        # letreiro do modelo: sai
        if abs(c.x) > 0.62 and c.z < 0.52 and (abs(c.y + 1.21) < 0.24 or abs(c.y - 1.31) < 0.24):
            return 'roda'
        if abs(c.x) < 0.78 and -1.1 < c.y < 1.65 and c.z > 0.45: return 'interno'   # cromados do interior
        return 'cromo'
    if mat == 'plastic': return None                                   # placas: saem
    if mat == 'material': return 'pintura'
    if mat == 'glass_window':
        if c.z > 0.92: return 'vidro'                                  # janelas
        if c.y < -1.5 and 0.56 < c.z < 0.84 and abs(c.x) > 0.30: return 'lente'   # faróis
        return 'plastico_brilho'                                       # grade e para-choques
    if mat in ('red_glass', 'Color_B07', 'Color_B08'): return 'lente_vermelha'
    if mat in ('interior', 'interior_2', 'int_5') or mat.startswith('auto_'):
        if mat == 'interior_2' and PLACA(c) and c.y > 0: return 'interno'      # suporte da placa traseira (aplainado adiante)
        if mat == 'interior_2' and (PLACA(c) or EMBLEMA_F(c)): return None   # suporte da placa e base do emblema (frente)
        return 'interno'
    if mat == 'Color_M09': return 'plastico'
    if mat == 'wheel': return 'pneu'
    return 'interno'

apagadas = 0
for o in malhas:
    antigos = [s.material.name if s.material else '' for s in o.material_slots]
    novos, idx, fora = {}, [], []
    for f in o.data.polygons:
        p = papel(antigos[f.material_index] if antigos else '', f.center)
        if p is None: fora.append(f.index); p = 'plastico'
        if p not in novos: novos[p] = len(novos)
        idx.append(novos[p])
    o.data.materials.clear()
    for p in sorted(novos, key=novos.get): o.data.materials.append(M[p])
    o.data.polygons.foreach_set('material_index', idx)
    if fora:
        bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in fora], context='FACES')
        bm.to_mesh(o.data); bm.free(); apagadas += len(fora)
malhas = [o for o in malhas if len(o.data.polygons)]
for o in [o for o in bpy.data.objects if o.type == 'MESH' and not len(o.data.polygons)]:
    bpy.data.objects.remove(o, do_unlink=True)
print('faces apagadas (emblemas, letreiro, placas)', apagadas)

# ── vidros: o modelo tem duas lâminas (a de fora e outra ~5 mm por dentro). No render dá
# no mesmo, mas no Showroom 3D (navegador) duas superfícies transparentes tão juntas
# brigam na ordem de desenho e o vidro fica cheio de blocos. Fica só a lâmina de fora:
# do centro de cada face de vidro, um raio pra fora do carro; se bate em outra face de
# vidro logo adiante, a face é da lâmina de dentro ──────────────────────────────────────
from mathutils.bvhtree import BVHTree
faces_v, vs_v, pol_v = [], [], []
for o in malhas:
    mats = list(o.data.materials); mw = o.matrix_world
    for f in o.data.polygons:
        if mats[f.material_index] is M['vidro']:
            base = len(vs_v); vs_v += [mw @ o.data.vertices[i].co for i in f.vertices]
            pol_v.append(list(range(base, len(vs_v)))); faces_v.append((o, f.index, mw @ f.center))
dentro_v = {}
if pol_v:
    bvh = BVHTree.FromPolygons(vs_v, pol_v)
    C0 = Vector((0, 0, 0.75))
    for k, (o, i, c) in enumerate(faces_v):
        d = (c - C0).normalized()
        loc, nor, idx, dist = bvh.ray_cast(c + d * 0.0015, d, 0.025)
        if idx is not None and idx != k: dentro_v.setdefault(o.name, []).append(i)
for nome_o, idx in dentro_v.items():
    o = bpy.data.objects[nome_o]
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in idx], context='FACES')
    bm.to_mesh(o.data); bm.free()
# o vidro vem em retalhos com vértices repetidos nas bordas: no navegador as normais do
# vidro são refeitas pela malha, e cada retalho sairia com o seu sombreamento (blocos).
# Solda os vértices das faces de vidro
soldados = 0
for o in malhas:
    mats = list(o.data.materials)
    if M['vidro'] not in mats: continue
    iv = mats.index(M['vidro'])
    bm = bmesh.new(); bm.from_mesh(o.data)
    vs = list({v for f in bm.faces if f.material_index == iv for v in f.verts})
    n0 = len(bm.verts); bmesh.ops.remove_doubles(bm, verts=vs, dist=0.0005); soldados += n0 - len(bm.verts)
    bm.to_mesh(o.data); bm.free()
print('vidro: %d vértices repetidos soldados' % soldados)
print('vidro: lâmina de dentro apagada,', sum(map(len, dentro_v.values())), 'de', len(faces_v), 'faces')
malhas = [o for o in malhas if len(o.data.polygons)]
for o in [o for o in bpy.data.objects if o.type == 'MESH' and not len(o.data.polygons)]:
    bpy.data.objects.remove(o, do_unlink=True)

# ── grade da frente: o buraco do emblema (faixa de cima) e o da placa (faixa de baixo)
# é preenchido com a própria grade, copiada de um trecho ao lado e deslocada por um
# número inteiro de repetições do desenho (P, medido no modelo: 14,9 cm nos hexágonos de
# cima e 10,3 cm nos de baixo). Assim o desenho continua sem emenda: a metade direita do
# buraco vem de x + kP, a esquerda de x − kP, e as duas se encontram no meio porque
# 2kP é um múltiplo do período. A curva do para-choque (recuo y em função de x) é
# corrigida na cópia ─────────────────────────────────────────────────────────────────────
remendos = []    # (objeto, teste de posição) das faces da grade refeitas: normais novas

def grade_transladada(z0, z1, W, P):
    k = math.ceil(W / P - 1e-6); D = k * P          # deslocamento: k períodos ≥ meia largura
    na_faixa = lambda c: z0 < c.z < z1 and c.y < -1.70
    # recuo da grade (y) em função de x: y = a2·x². a2 é medido na emenda: a frente da
    # grade (menor y por faixa de z) em x = W tem de casar com a do trecho copiado (W + D)
    def frente(x0):
        q = {}
        for o in malhas:
            mats = list(o.data.materials)
            for f in o.data.polygons:
                if mats[f.material_index] is M['pintura'] or not na_faixa(f.center): continue
                for i in f.vertices:
                    c = o.data.vertices[i].co
                    if abs(abs(c.x) - x0) < 0.006:
                        k = round(c.z / 0.01); q[k] = min(q.get(k, 9), c.y)
        return q
    fa, fb = frente(W), frente(W + D)
    dif = [fa[k] - fb[k] for k in fa if k in fb]
    a2 = float(np.median(dif)) / (W * W - (W + D) ** 2) if dif else 0
    curva = lambda x: a2 * x * x
    print('recuo da grade: a2 = %.3f (%d faixas de z)' % (a2, len(dif)))
    novas = 0
    for o in malhas:
        mats = list(o.data.materials)
        if not any(mats[f.material_index] is not M['pintura'] and na_faixa(f.center) and abs(f.center.x) < D + W for f in o.data.polygons):
            continue
        bm = bmesh.new(); bm.from_mesh(o.data)
        for x0 in (-W, W, -D, D, -D - W, D + W):
            geo = [e for e in bm.edges] + [f for f in bm.faces]
            bmesh.ops.bisect_plane(bm, geom=geo + list(bm.verts), plane_co=(x0, 0, 0), plane_no=(1, 0, 0))
        grade = lambda f: mats[f.material_index] is not M['pintura'] and na_faixa(f.calc_center_median())
        miolo = [f for f in bm.faces if grade(f) and abs(f.calc_center_median().x) < W]
        bmesh.ops.delete(bm, geom=miolo, context='FACES')
        for lado in (-1, 1):
            fonte = [f for f in bm.faces if grade(f) and D < lado * f.calc_center_median().x < D + W]
            if not fonte: continue
            d = bmesh.ops.duplicate(bm, geom=fonte)
            for v in [g for g in d['geom'] if isinstance(g, bmesh.types.BMVert)]:
                x = v.co.x; xn = x - lado * D
                v.co.x = xn; v.co.y += curva(xn) - curva(x)
            novas += len([g for g in d['geom'] if isinstance(g, bmesh.types.BMFace)])
        bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if min(abs(abs(v.co.x) - W), abs(v.co.x)) < 1e-4], dist=1e-4)
        bm.to_mesh(o.data); bm.free()
        # a grade da faixa inteira ganha normais novas (só o remendo ficaria com outro brilho)
        remendos.append((o.name, lambda c, m, na_faixa=na_faixa: na_faixa(c) and m is not M['pintura']))
    print('grade completada: faixa z %.2f-%.2f, deslocamento %.3f m, %d faces novas' % (z0, z1, D, novas))

grade_transladada(0.56, 0.75, 0.13, 0.149)      # emblema
grade_transladada(0.24, 0.56, 0.165, 0.103)     # placa

# ── relevos que sobram (oval do emblema na tampa e suporte da placa traseira): os
# vértices de dentro vão pra superfície em volta (ajuste quadrático y(x, z) num anel) ──
def aplica_normais(o, nv):
    """Normais por vértice (nv: índice → normal) nas faces com todos os vértices em nv.
    Antes, desvira as faces cuja frente está do lado contrário da normal (o modelo tem
    faces viradas: no navegador, com material de dois lados, elas ficariam invertidas)."""
    me = o.data
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    vira = []
    for f in bm.faces:
        if all(v.index in nv for v in f.verts):
            m = sum((Vector(nv[v.index]) for v in f.verts), Vector())
            if f.normal.dot(m) < 0: vira.append(f)
    if vira: bmesh.ops.reverse_faces(bm, faces=vira); bm.to_mesh(me)
    bm.free()
    cn = [tuple(n.vector) for n in me.corner_normals]
    for p in me.polygons:
        if all(i in nv for i in p.vertices):
            for l in p.loop_indices: cn[l] = nv[me.loops[l].vertex_index]
    me.normals_split_custom_set(cn)
    return len(vira)

def aplainar(mat, dentro, anel, nome, normais=False):
    vs_dentro, vs_anel, A = [], [], []
    for o in malhas:
        mats = list(o.data.materials)
        if mat not in mats: continue
        im = mats.index(mat)
        vp = {v for f in o.data.polygons if f.material_index == im for v in f.vertices}
        for i in vp:
            c = o.data.vertices[i].co
            if dentro(c): vs_dentro.append((o, i))
            elif anel(c): A.append((c.x, c.z, c.y)); vs_anel.append((o, i))
    A = np.array(A)
    X = np.c_[np.ones(len(A)), A[:, 0], A[:, 1], A[:, 0] ** 2, A[:, 1] ** 2, A[:, 0] * A[:, 1]]
    k, *_ = np.linalg.lstsq(X, A[:, 2], rcond=None)
    for o, i in vs_dentro:
        c = o.data.vertices[i].co
        c.y = k @ np.array([1, c.x, c.z, c.x ** 2, c.z ** 2, c.x * c.z])
    for nome_o in {o.name for o, _ in vs_dentro}:
        o = bpy.data.objects[nome_o]
        # as normais do modelo ainda desenham o relevo antigo no reflexo; nos
        # vértices aplainados elas passam a ser as da superfície ajustada (gradiente de
        # y − f(x, z), virado pra fora: +y na traseira)
        me = o.data; nv = {}
        # na peça escura também no anel em volta (senão as faces da borda ficam com dentes
        # no reflexo); na lataria só dentro (no anel o ajuste marcaria um retângulo)
        for i in {i for oo, i in vs_dentro + (vs_anel if normais else []) if oo is o}:
            x, z = me.vertices[i].co.x, me.vertices[i].co.z
            nv[i] = tuple(Vector((-(k[1] + 2 * k[3] * x + k[5] * z), 1, -(k[2] + 2 * k[4] * z + k[5] * x))).normalized())
        aplica_normais(o, nv)
    print(nome, 'aplainado:', len(vs_dentro), 'vértices, anel', len(A))

aplainar(M['pintura'], lambda c: abs(c.x) < 0.14 and 0.755 < c.z < 0.935 and c.y > 1.8,
         lambda c: abs(c.x) < 0.24 and 0.70 < c.z < 0.99 and c.y > 1.8 and not (abs(c.x) < 0.16 and 0.74 < c.z < 0.95),
         'relevo do emblema traseiro')
aplainar(M['interno'], lambda c: abs(c.x) < 0.165 and 0.35 < c.z < 0.59 and c.y > 1.88,
         lambda c: abs(c.x) < 0.30 and 0.33 < c.z < 0.62 and c.y > 1.88 and not (abs(c.x) < 0.18 and 0.34 < c.z < 0.60),
         'suporte da placa traseira', normais=True)   # painel preto: normais da superfície ajustada

# normais recalculadas só nas faces refeitas (grade copiada e painel da placa traseira):
# elas saem pra um objeto próprio, liso com quinas vivas acima de 35°. O resto da peça
# (inclusive os vidros, que dividem material com o preto brilhante da grade) mantém as
# normais do modelo: sem elas, as janelas e a lataria ficam facetadas
refeitas = 0
for nome_o, teste in remendos:
    o = bpy.data.objects[nome_o]
    mats = list(o.data.materials)
    if not any(teste(p.center, mats[p.material_index]) for p in o.data.polygons): continue
    n = o.copy(); n.data = o.data.copy(); n.name = o.name + '_remendo'
    for c in o.users_collection: c.objects.link(n)
    for ob, fica in ((o, False), (n, True)):          # o original perde as faces refeitas, a cópia fica só com elas
        bm = bmesh.new(); bm.from_mesh(ob.data); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if teste(f.calc_center_median(), mats[f.material_index]) != fica], context='FACES')
        bm.to_mesh(ob.data); bm.free()
    with bpy.context.temp_override(object=n, active_object=n, selected_objects=[n], selected_editable_objects=[n]):
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    n.data.shade_smooth(); n.data.set_sharp_from_angle(angle=math.radians(35))
    malhas.append(n); refeitas += len(n.data.polygons)
print('normais recalculadas em', refeitas, 'faces refeitas')

# ── nome LYRA em relevo, no lugar e no tamanho do letreiro original ─────────────────────
L = np.array([c[:] for c in letreiro])
lo, hi = L.min(0), L.max(0)
NOME_X, NOME_Z = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
NOME_L, NOME_A = max(hi[0] - lo[0], 0.08), max(hi[2] - lo[2], 0.02)
print('letreiro original: centro x %.3f z %.3f, %.3f x %.3f m' % (NOME_X, NOME_Z, NOME_L, NOME_A))
for o in malhas: o.data.update()
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
y_tras = max(v.co.y for o in malhas for v in o.data.vertices)
ok, loc, nor, *_ = sc.ray_cast(dg, Vector((NOME_X, y_tras + 1, NOME_Z)), Vector((0, -1, 0)))
txt = bpy.data.curves.new('lyra', 'FONT'); txt.body = 'LYRA'
txt.font = bpy.data.fonts.load(FONTE); txt.align_x = 'CENTER'; txt.align_y = 'CENTER'
txt.size = 0.04; txt.space_character = 1.15; txt.extrude = 0.002
nome = bpy.data.objects.new('lyra', txt); sc.collection.objects.link(nome)
txt.materials.append(M['cromo'])
bpy.context.view_layer.objects.active = nome; nome.select_set(True)
bpy.ops.object.convert(target='MESH')
nome = bpy.context.view_layer.objects.active
V = np.array([v.co[:] for v in nome.data.vertices]); tam = V.max(0) - V.min(0)
nome.data.transform(Matrix.Translation(Vector(-(V.max(0) + V.min(0)) / 2)))
nome.data.transform(Matrix.Diagonal((NOME_L / tam[0], NOME_A / tam[1], 1, 1)))   # mesmo tamanho do original
nome.location = (loc.x, loc.y + 0.002, loc.z)
# letras retas: eixo x do texto na horizontal, z na normal da tampa
zx = Vector((nor.x, nor.y, nor.z)).normalized()
xx = Vector((0, 0, 1)).cross(zx).normalized()
yx = zx.cross(xx)
nome.rotation_euler = Matrix((xx, yx, zx)).transposed().to_euler()

for o in bpy.context.scene.objects:
    if o.type == 'MESH':
        o.name = 'lyra_' + (o.data.materials[0].name if o.data.materials and o.data.materials[0] else 'peca')
        o.data.name = o.name
for m in list(bpy.data.materials):
    if m.users == 0 and m.name != 'pintura': bpy.data.materials.remove(m)
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
M['pintura'].use_fake_user = True
# ── vidros com reflexo liso: as normais do modelo são onduladas e as refeitas pela
# malha ficam em blocos. Cada vidro (pedaço conectado) ganha as normais de uma
# superfície suave ajustada a ele: altura sobre o plano médio (PCA) como polinômio de
# 3º grau nas duas direções do plano ───────────────────────────────────────────────────
def normais_lisas(mat, minimo=30):
    feitos = 0
    for o in malhas:
        mats = list(o.data.materials)
        if mat not in mats: continue
        iv = mats.index(mat); me = o.data
        bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
        livres = {f.index for f in bm.faces if f.material_index == iv}
        grupos = []
        while livres:
            pilha = [livres.pop()]; g = []
            while pilha:
                i = pilha.pop(); g.append(i)
                for e in bm.faces[i].edges:
                    for f2 in e.link_faces:
                        if f2.index in livres: livres.discard(f2.index); pilha.append(f2.index)
            grupos.append(g)
        nv = {}
        for g in grupos:
            vs = sorted({v.index for i in g for v in bm.faces[i].verts})
            if len(vs) < minimo: continue
            P = np.array([me.vertices[i].co[:] for i in vs]); c0 = P.mean(0)
            _, _, Vt = np.linalg.svd(P - c0, full_matrices=False); u, v, w = Vt
            Q = P - c0; a, b, h = Q @ u, Q @ v, Q @ w
            esc = max(np.abs(a).max(), np.abs(b).max(), 1e-6); a, b = a / esc, b / esc
            X = np.c_[np.ones_like(a), a, b, a * a, a * b, b * b, a ** 3, a * a * b, a * b * b, b ** 3]
            k, *_ = np.linalg.lstsq(X, h, rcond=None)
            fora = Vector(c0) - Vector((0, 0, 0.75))
            for i, aa, bb in zip(vs, a, b):
                ha = (k[1] + 2 * k[3] * aa + k[4] * bb + 3 * k[6] * aa * aa + 2 * k[7] * aa * bb + k[8] * bb * bb) / esc
                hb = (k[2] + k[4] * aa + 2 * k[5] * bb + k[7] * aa * aa + 2 * k[8] * aa * bb + 3 * k[9] * bb * bb) / esc
                n = w - ha * u - hb * v; n = n / np.linalg.norm(n)
                if np.dot(n, fora[:]) < 0: n = -n
                nv[i] = tuple(n)
            feitos += 1
        bm.free(); viradas = aplica_normais(o, nv)
        if viradas: print('  %s: %d faces de vidro desviradas' % (o.name, viradas))
    return feitos
print('vidros com normais lisas:', normais_lisas(M['vidro']))

# o vidro da Lyra já sai com normais boas do Blender (liso, curvo): com o nome
# "vidro_escuro_liso" o Showroom 3D usa essas normais em vez de refazer pela malha (o que
# conserta os modelos do SketchUp, mas aqui deixava o vidro manchado em blocos)
M['vidro'].name = 'vidro_escuro_liso'

# a Lyra não tem textura nenhuma, mas o modelo traz UV solto em cada triângulo: na
# exportação cada triângulo viraria uma peça separada (o vidro, que tem as normais
# refeitas no navegador, ficaria todo facetado). Sem UV os vértices ficam unidos
for o in bpy.data.objects:
    if o.type == 'MESH':
        while o.data.uv_layers: o.data.uv_layers.remove(o.data.uv_layers[0])

estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
P = np.array([v.co[:] for o in bpy.data.objects if o.name.startswith('lyra_') for v in o.data.vertices])
print('ok', len([o for o in bpy.data.objects if o.name.startswith('lyra_')]), 'peças',
      'caixa', P.min(0).round(2), P.max(0).round(2), 'tampa', tuple(round(x, 3) for x in loc), ok)
