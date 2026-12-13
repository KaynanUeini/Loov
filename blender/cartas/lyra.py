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

# ── grade da frente: o buraco do emblema (faixa de cima) e o da placa (faixa de baixo)
# é preenchido com o desenho vizinho espelhado nas bordas do buraco (a grade é
# simétrica: as duas metades se encontram no meio sem emenda). A curva do para-choque
# (recuo y em função de x) é corrigida na cópia ───────────────────────────────────────
mexidos = set()   # peças da grade com faces copiadas: as normais do modelo deixam de valer

def grade_espelhada(z0, z1, W):
    na_faixa = lambda c: z0 < c.z < z1 and c.y < -1.70
    pts = []
    for o in malhas:
        mats = list(o.data.materials)
        for f in o.data.polygons:
            if mats[f.material_index] is not M['pintura'] and na_faixa(f.center) and W < abs(f.center.x) < 0.6:
                pts.append((f.center.x, f.center.y))
    pts = np.array(pts)
    # frente da grade por faixa de x (o menor y), ajustada por uma parábola em x
    bins = np.arange(W, 0.6, 0.02); fx, fy = [], []
    for b in bins:
        q = pts[(np.abs(pts[:, 0]) >= b) & (np.abs(pts[:, 0]) < b + 0.02)]
        if len(q): fx.append(b + 0.01); fy.append(q[:, 1].min())
    a2, _, a0 = np.polyfit(fx, fy, 2) if len(fx) > 2 else (0, 0, 0)
    curva = lambda x: a2 * x * x
    novas = 0
    for o in malhas:
        mats = list(o.data.materials)
        if not any(mats[f.material_index] is not M['pintura'] and na_faixa(f.center) and abs(f.center.x) < 2 * W for f in o.data.polygons):
            continue
        bm = bmesh.new(); bm.from_mesh(o.data)
        for x0 in (-W, W):
            geo = [e for e in bm.edges] + [f for f in bm.faces]
            bmesh.ops.bisect_plane(bm, geom=geo + list(bm.verts), plane_co=(x0, 0, 0), plane_no=(1, 0, 0))
        bm.faces.ensure_lookup_table()
        grade = lambda f: mats[f.material_index] is not M['pintura'] and na_faixa(f.calc_center_median())
        miolo = [f for f in bm.faces if grade(f) and abs(f.calc_center_median().x) < W]
        bmesh.ops.delete(bm, geom=miolo, context='FACES')
        for lado in (-1, 1):
            fonte = [f for f in bm.faces if grade(f) and W < lado * f.calc_center_median().x < 2 * W]
            if not fonte: continue
            d = bmesh.ops.duplicate(bm, geom=fonte)
            vs = [g for g in d['geom'] if isinstance(g, bmesh.types.BMVert)]
            for v in vs:
                x = v.co.x; xn = 2 * lado * W - x
                v.co.x = xn; v.co.y += curva(xn) - curva(x)
            fs = [g for g in d['geom'] if isinstance(g, bmesh.types.BMFace)]
            bmesh.ops.reverse_faces(bm, faces=fs); novas += len(fs)
        bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if abs(abs(v.co.x) - W) < 1e-4], dist=1e-4)
        bm.to_mesh(o.data); bm.free(); mexidos.add(o.name)
    print('grade completada: faixa z %.2f-%.2f, %d faces novas' % (z0, z1, novas))

grade_espelhada(0.56, 0.75, 0.13)      # emblema
grade_espelhada(0.24, 0.56, 0.165)     # placa

# ── relevos que sobram (oval do emblema na tampa e suporte da placa traseira): os
# vértices de dentro vão pra superfície em volta (ajuste quadrático y(x, z) num anel) ──
def aplainar(mat, dentro, anel, nome, normais=False):
    vs_dentro, A = [], []
    for o in malhas:
        mats = list(o.data.materials)
        if mat not in mats: continue
        im = mats.index(mat)
        vp = {v for f in o.data.polygons if f.material_index == im for v in f.vertices}
        for i in vp:
            c = o.data.vertices[i].co
            if dentro(c): vs_dentro.append((o, i))
            elif anel(c): A.append((c.x, c.z, c.y))
    A = np.array(A)
    X = np.c_[np.ones(len(A)), A[:, 0], A[:, 1], A[:, 0] ** 2, A[:, 1] ** 2, A[:, 0] * A[:, 1]]
    k, *_ = np.linalg.lstsq(X, A[:, 2], rcond=None)
    for o, i in vs_dentro:
        if normais: mexidos.add(o.name)
        c = o.data.vertices[i].co
        c.y = k @ np.array([1, c.x, c.z, c.x ** 2, c.z ** 2, c.x * c.z])
    print(nome, 'aplainado:', len(vs_dentro), 'vértices, anel', len(A))

aplainar(M['pintura'], lambda c: abs(c.x) < 0.14 and 0.755 < c.z < 0.935 and c.y > 1.8,
         lambda c: abs(c.x) < 0.24 and 0.70 < c.z < 0.99 and c.y > 1.8 and not (abs(c.x) < 0.16 and 0.74 < c.z < 0.95),
         'relevo do emblema traseiro')
aplainar(M['interno'], lambda c: abs(c.x) < 0.165 and 0.35 < c.z < 0.59 and c.y > 1.88,
         lambda c: abs(c.x) < 0.30 and 0.33 < c.z < 0.62 and c.y > 1.88 and not (abs(c.x) < 0.18 and 0.34 < c.z < 0.60),
         'suporte da placa traseira', normais=True)   # painel preto: normais recalculadas

# normais recalculadas nas peças da grade (as do modelo, copiadas e espelhadas, davam
# reflexos tortos): liso, com quinas vivas acima de 35°. Na lataria não: ela é de poucos
# polígonos e depende das normais do modelo pra ficar lisa
for nome_o in mexidos:
    o = bpy.data.objects[nome_o]
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o], selected_editable_objects=[o]):
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    o.data.shade_smooth(); o.data.set_sharp_from_angle(angle=math.radians(35))
print('normais recalculadas em', len(mexidos), 'peças')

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
estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
P = np.array([v.co[:] for o in bpy.data.objects if o.name.startswith('lyra_') for v in o.data.vertices])
print('ok', len([o for o in bpy.data.objects if o.name.startswith('lyra_')]), 'peças',
      'caixa', P.min(0).round(2), P.max(0).round(2), 'tampa', tuple(round(x, 3) for x in loc), ok)
