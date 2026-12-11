# Vela: o hatch compacto das Cartas (carta Comum, branco e laranja). Monta o
# carro_loov.blend a partir do modelo de base "Chevrolet Onix 2024" de UZBEK 3D
# (Sketchfab, CC BY 4.0: uso comercial e versões modificadas permitidos com crédito, que
# fica na página /creditos), com mudanças pra virar um carro nosso:
#  - sem os emblemas da marca (gravatas da grade, da tampa e das calotas) e sem os
#    letreiros do modelo e da versão na tampa traseira; entra o nome VELA em relevo no
#    lugar e no tamanho do letreiro original do modelo;
#  - pneus sem a textura com marca e medidas (borracha lisa);
#  - sem placa (a placa real e o suporte saem);
#  - desenho nosso pra não ficar igual ao carro real: teto e capas dos retrovisores em preto
#    brilhante (bicolor), rodas grafite e lanternas fumê;
#  - materiais das Cartas (pintura trocável, vidro fumê, lentes, rodas) e nomes neutros.
# O modelo vem de SketchUp: um material só pra quase tudo e a cor de cada peça na cor do
# vértice; o papel de cada face sai dessa cor (e da posição, pra lentes e rodas).
# Eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso: blender -b -P vela.py -- <modelo.glb> <pasta de saída>  → <saída>/carro_loov.blend
import sys, os, math
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh
import numpy as np
from mathutils import Vector, Matrix
from PIL import Image, ImageDraw, ImageFont
import materiais, estudio
from carro_loov import mats_extra

GLB, SAIDA = sys.argv[sys.argv.index('--') + 1:][:2]
os.makedirs(SAIDA, exist_ok=True)
COMPRIMENTO = 4.47                                     # m (medida pública do hatch)
FONTE = '/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf'

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
sc = bpy.context.scene
malhas = [o for o in bpy.data.objects if o.type == 'MESH']

# ── peças soltas, transformação aplicada ─────────────────────────────────────────────────
for o in malhas:
    mw = o.matrix_world.copy(); o.parent = None
    if o.data.users > 1: o.data = o.data.copy()
    o.data.transform(mw); o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o, do_unlink=True)

# ── cor de cada face (a cor do vértice do primeiro canto) e o material original ─────────
def cores_faces(o):
    me = o.data; a = me.attributes.get('Color')
    if not a: return [None] * len(me.polygons)
    C = np.zeros(len(a.data) * 4); a.data.foreach_get('color', C); C = (C.reshape(-1, 4)[:, :3] * 255).round().astype(int)
    if a.domain == 'CORNER': return [tuple(C[f.loop_start]) for f in me.polygons]
    return [tuple(C[f.vertices[0]]) for f in me.polygons]

# ── comprimento real, centro no meio, pneus no chão ─────────────────────────────────────
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
esc = COMPRIMENTO / (P[:, 1].max() - P[:, 1].min())
cx = (P[:, 0].max() + P[:, 0].min()) / 2
cy = (P[:, 1].max() + P[:, 1].min()) / 2
pneus = [o for o in malhas if o.material_slots and o.material_slots[0].material and o.material_slots[0].material.name == 'ID219_1']
z0 = min(v.co.z for o in pneus for v in o.data.vertices)
for o in malhas: o.data.transform(Matrix.Scale(esc, 4) @ Matrix.Translation((-cx, -cy, -z0)))

# ── materiais das Cartas ────────────────────────────────────────────────────────────────
M = materiais.criar(); mats_extra(M, (0.80, 0.80, 0.78))
Pr = materiais.principled
M['interno'] = Pr('interno', (0.035, 0.035, 0.037), 0.6)
M['cinza'] = Pr('plastico_cinza', (0.10, 0.10, 0.105), 0.5)            # para-choque inferior e soleiras
M['roda'] = Pr('roda_grafite', (0.10, 0.10, 0.11), 0.28, metal=1.0)       # rodas grafite (o original é prata)
M['lente_vermelha'] = Pr('lente_fume', (0.045, 0.003, 0.004), 0.05, ior=1.5, coat=1.0)   # lanternas fumê

DOURADO = (198, 166, 84)                                   # gravatas da marca
def papel(mat, cor, c):
    if mat == 'ID61':                                      # vidro: faróis na frente, janelas no resto
        return 'lente' if c.y < -1.85 and c.z < 0.95 else 'vidro'
    if mat in ('ID118', 'ID219', 'ID219_0'): return 'lente_vermelha'
    if mat == 'ID570': return 'lente'                      # piscas: lente clara
    if mat == 'ID219_1': return 'pneu'
    if mat == 'ID74_0': return 'fora'                      # placa: sai
    if cor == DOURADO: return None                          # apaga
    r, g, b = cor
    if r > 40 and g == 0: return 'lente_vermelha'          # refletores e lanternas
    if r == g == b:
        if r >= 245: return 'pintura'
        if r == 239: return 'lente'                       # faróis de neblina
        if r == 212: return 'roda'
        if r in (124, 80): return 'roda_escura'           # discos e cubos
        if r == 127: return 'cinza'
        if r in (0, 13, 19, 58): return 'plastico'
    return 'interno'

apagar, dourados, placas = 0, [], []
for o in malhas:
    antigos = [s.material.name if s.material else '' for s in o.material_slots]
    cores = cores_faces(o)
    novos, idx, fora = {}, [], []
    for f, cor in zip(o.data.polygons, cores):
        p = papel(antigos[f.material_index] if antigos else '', cor, f.center)
        if p is None: dourados.append(f.center.copy())
        if p in (None, 'fora'):
            fora.append(f.index)
            if p == 'fora': placas += [o.data.vertices[v].co.copy() for v in f.vertices]
            p = 'plastico'
        if p not in novos: novos[p] = len(novos)
        idx.append(novos[p])
    o.data.materials.clear()
    for p in sorted(novos, key=novos.get): o.data.materials.append(M[p])
    o.data.polygons.foreach_set('material_index', idx)
    if fora:
        bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in fora], context='FACES')
        bm.to_mesh(o.data); bm.free(); apagar += len(fora)
    if o.data.attributes.get('Color'): o.data.attributes.remove(o.data.attributes['Color'])
print('faces douradas apagadas', apagar)

# ── desenho nosso: teto e capas dos retrovisores em preto brilhante (bicolor) ──────────
mudadas = 0
for o in malhas:
    mats = list(o.data.materials)
    if M['pintura'] not in mats: continue
    ip = mats.index(M['pintura'])
    if M['plastico_brilho'] not in mats: o.data.materials.append(M['plastico_brilho'])
    ib = list(o.data.materials).index(M['plastico_brilho'])
    for f in o.data.polygons:
        if f.material_index != ip: continue
        c, n = f.center, f.normal
        teto = c.z > 1.36 and n.z > 0.55 and abs(c.y) < 1.4
        espelho = abs(c.x) > 0.84 and -0.9 < c.y < -0.4 and c.z > 0.95
        if teto or espelho: f.material_index = ib; mudadas += 1
print('faces no preto (teto e retrovisores)', mudadas)

# ── letreiros da tampa e contorno das gravatas: ilhas pequenas nessas regiões ─────────
REGIOES = [(-0.75, 0.75, 1.95, 2.4, 0.55, 1.15, 0.2, 0)]   # x0 x1 y0 y1 z0 z1, tamanho máximo e mínimo (altura) da ilha
grupos = []                                                # caixas das gravatas (o dourado apagado)
for c in dourados:
    for g in grupos:
        if (g[0] - c).length < 0.15: g[1].append(c); break
    else: grupos.append([c, [c]])
for _, cs in grupos:
    Q = np.array([c[:] for c in cs]); lo, hi = Q.min(0) - 0.03, Q.max(0) + 0.03
    REGIOES.append((lo[0], hi[0], lo[1], hi[1], lo[2], hi[2], 0.2, 0))
print('gravatas', len(grupos))
# moldura da gravata da grade: faz parte das barras (não é ilha solta). Corta as barras
# em x = ±W (um pouco além do emblema), apaga o miolo e liga as duas pontas com faces retas
# (a grade é simétrica: cada aresta da ponta esquerda encontra o espelho dela na direita).
# As barras atravessam o centro inteiras, sem sinal do emblema.
for _, cs in grupos:
    Q = np.array([c[:] for c in cs]); lo, hi = Q.min(0), Q.max(0)
    if lo[1] > -2.0: continue                              # só a da frente
    W = 0.16
    faixa = lambda c: lo[2] - 0.015 < c.z < hi[2] + 0.045 and lo[1] - 0.015 < c.y < hi[1] + 0.09
    for o in malhas:
        mats = o.data.materials
        ok_ = lambda f: mats[f.material_index] not in (M['pintura'], M['vidro'], M['lente'])
        if not any(ok_(f) and abs(f.center.x) < W and faixa(f.center) for f in o.data.polygons): continue
        bm = bmesh.new(); bm.from_mesh(o.data)
        alvo = [f for f in bm.faces if ok_(f) and faixa(f.calc_center_median())]
        for sx in (-1, 1):
            g = list({v for f in alvo for v in f.verts}) + list({e for f in alvo for e in f.edges}) + alvo
            bmesh.ops.bisect_plane(bm, geom=g, plane_co=(sx * W, 0, 0), plane_no=(1, 0, 0))
            alvo = [f for f in bm.faces if ok_(f) and faixa(f.calc_center_median())]
        miolo = [f for f in alvo if abs(f.calc_center_median().x) < W]
        bmesh.ops.delete(bm, geom=miolo, context='FACES')
        ponta = [e for e in bm.edges if e.is_boundary and all(abs(v.co.x + W) < 1e-4 for v in e.verts)]
        novas = []
        for e in ponta:
            a, b = e.verts
            a2 = bm.verts.new((W, a.co.y, a.co.z)); b2 = bm.verts.new((W, b.co.y, b.co.z))
            try: novas.append(bm.faces.new((a, b, b2, a2)))
            except ValueError: pass
        bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if abs(v.co.x - W) < 1e-4], dist=0.0003)
        bm.normal_update()
        print('grade', o.name, 'miolo', len(miolo), 'emenda', len(novas), 'vertices no corte', sum(abs(v.co.x + W) < 1e-4 for v in bm.verts), 'bordas', sum(e.is_boundary for e in bm.edges))
        bm.to_mesh(o.data); bm.free()

# suporte e moldura da placa: ilhas pequenas no retângulo onde ela ficava (frente e trás)
for lado in (-1, 1):
    Q = np.array([c[:] for c in placas if np.sign(c.y) == lado])
    if len(Q): lo, hi = Q.min(0) - 0.07, Q.max(0) + 0.07; REGIOES.append((lo[0], hi[0], lo[1] - 0.06, hi[1] + 0.06, lo[2], hi[2], 0.6, 0.1))   # só o suporte (do tamanho da placa), não as barras da grade
PRESERVA = {M[k].name for k in ('pintura', 'lente', 'lente_vermelha', 'vidro')}
ilhas, letras = 0, []
for o in malhas:
    bm = bmesh.new(); bm.from_mesh(o.data); bm.verts.ensure_lookup_table()
    vis, lixo = set(), []
    for v in bm.verts:
        if v.index in vis: continue
        pilha, comp = [v], []
        vis.add(v.index)
        while pilha:
            a = pilha.pop(); comp.append(a)
            for e in a.link_edges:
                b = e.other_vert(a)
                if b.index not in vis: vis.add(b.index); pilha.append(b)
        Q = np.array([c.co[:] for c in comp]); lo, hi = Q.min(0), Q.max(0)
        if max(hi - lo) > 0.6: continue
        mats = {o.data.materials[f.material_index].name for c in comp for f in c.link_faces}
        if not mats or mats & PRESERVA: continue
        if any(max(hi - lo) <= r[6] and hi[2] - lo[2] >= r[7] and lo[0] >= r[0] and hi[0] <= r[1] and lo[1] >= r[2] and hi[1] <= r[3] and lo[2] >= r[4] and hi[2] <= r[5] for r in REGIOES):
            lixo += comp; ilhas += 1; letras.append((lo, hi))
    bmesh.ops.delete(bm, geom=lixo, context='VERTS')
    bm.to_mesh(o.data); bm.free()
print('letreiros apagados', ilhas)

# ── grade: o modelo não tem as barras atrás da placa; emenda as três barras de cada lado ──
# (as barras terminam em x = ±0,214 m; liga o perfil da ponta esquerda ao espelho dele)
emendas = 0
for o in malhas:
    if not o.data.materials or o.data.materials[0] is not M['plastico']: continue
    Q = np.array([v.co[:] for v in o.data.vertices])
    if not len(Q): continue
    lo, hi = Q.min(0), Q.max(0)
    if not (-0.23 < hi[0] < -0.20 and lo[0] < -0.45 and lo[1] < -2.0 and 0.4 < lo[2] < 0.7): continue
    bm = bmesh.new(); bm.from_mesh(o.data)
    ponta = [e for e in bm.edges if all(v.co.x > hi[0] - 0.0015 for v in e.verts)]
    for e in ponta:
        a, b = e.verts
        a2 = bm.verts.new((-a.co.x, a.co.y, a.co.z)); b2 = bm.verts.new((-b.co.x, b.co.y, b.co.z))
        bm.faces.new((a, b, b2, a2))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
    bm.to_mesh(o.data); bm.free(); emendas += 1
print('barras emendadas', emendas)

# ── centro da grade: estende o perfil das barras (medido logo ao lado do corte) por cima
# do vão que ficou atrás do emblema; cada faixa leva o material que o raio encontrou ───────
for o in malhas: o.data.update()
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
for _, cs in grupos:
    Q = np.array([c[:] for c in cs]); lo, hi = Q.min(0), Q.max(0)
    if lo[1] > -2.0: continue
    W = 0.16; XM = -W - 0.012                               # onde mede o perfil (fora do corte)
    perfil = []
    for z in np.arange(hi[2] - 0.03, hi[2] + 0.06, 0.003):      # do meio da barra cinza pra cima
        ok, p, n, i, ob, _ = sc.ray_cast(dg, Vector((XM, -4, z)), Vector((0, 1, 0)))
        if ok and p.y < hi[1] + 0.06: perfil.append((p.y - 0.0015, z, ob.data.materials[ob.data.polygons[i].material_index]))
    me = bpy.data.meshes.new('grade_centro'); bm = bmesh.new()
    usados = []
    for (y0, z0, m0), (y1, z1, m1) in zip(perfil, perfil[1:]):
        if abs(y1 - y0) > 0.03: continue                   # pulo de uma barra pra outra
        if m0 not in usados: usados.append(m0)
        vs = [bm.verts.new((x, y, z)) for x, y, z in ((XM, y0, z0), (-XM, y0, z0), (-XM, y1, z1), (XM, y1, z1))]
        f = bm.faces.new(vs); f.material_index = usados.index(m0); f.smooth = True
    bm.normal_update()
    for f in bm.faces:                                     # normal pra frente (-y)
        if f.normal.y > 0: f.normal_flip()
    bm.to_mesh(me); bm.free()
    for m in usados: me.materials.append(m)
    ob = bpy.data.objects.new('grade_centro', me); sc.collection.objects.link(ob); malhas.append(ob)
    print('centro da grade', len(perfil), 'pontos', [m.name for m in usados])

# ── nome VELA em relevo, no lugar e no tamanho do letreiro original (tampa, lado direito) ─
# letreiro original: centro x 0,419 m, z 0,778 m; 12,2 cm de largura e 2,9 cm de altura
NOME_X, NOME_Z, NOME_L, NOME_A = 0.419, 0.778, 0.122, 0.029
for o in malhas: o.data.update()
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
y_tras = max(v.co.y for o in malhas for v in o.data.vertices)
ok, loc, nor, *_ = sc.ray_cast(dg, Vector((NOME_X, y_tras + 1, NOME_Z)), Vector((0, -1, 0)))
txt = bpy.data.curves.new('vela', 'FONT'); txt.body = 'VELA'
txt.font = bpy.data.fonts.load(FONTE); txt.align_x = 'CENTER'; txt.align_y = 'CENTER'
txt.size = 0.04; txt.space_character = 1.15; txt.extrude = 0.002
nome = bpy.data.objects.new('vela', txt); sc.collection.objects.link(nome)
txt.materials.append(M['cromo'])
bpy.context.view_layer.objects.active = nome; nome.select_set(True)
bpy.ops.object.convert(target='MESH')
nome = bpy.context.view_layer.objects.active
V = np.array([v.co[:] for v in nome.data.vertices]); tam = V.max(0) - V.min(0)
nome.data.transform(Matrix.Translation(Vector(-(V.max(0) + V.min(0)) / 2)))
nome.data.transform(Matrix.Diagonal((NOME_L / tam[0], NOME_A / tam[1], 1, 1)))   # mesmo tamanho do original
nome.location = (loc.x, loc.y + 0.002, loc.z)
# letras retas: eixo x do texto na horizontal (pra direita de quem olha de trás), z na normal
zx = Vector((nor.x, nor.y, nor.z)).normalized()
xx = Vector((0, 0, 1)).cross(zx).normalized()
yx = zx.cross(xx)
nome.rotation_euler = Matrix((xx, yx, zx)).transposed().to_euler()

for o in bpy.context.scene.objects:
    if o.type == 'MESH':
        o.name = 'vela_' + (o.data.materials[0].name if o.data.materials and o.data.materials[0] else 'peca')
        o.data.name = o.name
for m in list(bpy.data.materials):
    if m.users == 0 and m.name != 'pintura': bpy.data.materials.remove(m)
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
M['pintura'].use_fake_user = True
estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
P = np.array([v.co[:] for o in bpy.data.objects if o.name.startswith('vela_') for v in o.data.vertices])
print('ok', len([o for o in bpy.data.objects if o.name.startswith('vela_')]), 'peças',
      'caixa', P.min(0).round(2), P.max(0).round(2), 'tampa', tuple(round(x, 3) for x in loc), ok)
