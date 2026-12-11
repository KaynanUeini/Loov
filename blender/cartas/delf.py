# Delf: o hatch elétrico compacto das Cartas (carta Comum, cinza chumbo e creme). Monta o
# carro_loov.blend a partir do modelo de base "BYD Dolphin EV ULTRA 2026" de Levi
# (Sketchfab, Licença Padrão gratuita: uso comercial e versões modificadas permitidos; o
# crédito fica na página /creditos), com mudanças pra virar um carro nosso:
#  - sem emblemas e letreiros (os logos da grade e da tampa, o letreiro traseiro): as
#    placas dos emblemas viram preto brilhante e entra o nome DELF em relevo na tampa;
#  - telas do painel: a textura com logo e nome do modelo vira uma tela escura lisa;
#  - teto e capô em preto brilhante (bicolor), friso lateral prata;
#  - materiais das Cartas (pintura trocável, vidro fumê, lentes, rodas) e nomes neutros.
# Eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso: blender -b -P delf.py -- <modelo.usdz> <pasta de saída>  → <saída>/carro_loov.blend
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
COMPRIMENTO = 4.29                                     # m (medida pública do hatch)
FONTE = '/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf'

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=USDZ)
sc = bpy.context.scene
malhas = [o for o in bpy.data.objects if o.type == 'MESH']

# ── peças soltas, transformação aplicada; comprimento real, centro no meio, pneus no chão ──
for o in malhas:
    mw = o.matrix_world.copy(); o.parent = None
    if o.data.users > 1: o.data = o.data.copy()
    o.data.transform(mw); o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o, do_unlink=True)
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
esc = COMPRIMENTO / (P[:, 1].max() - P[:, 1].min())
cy = (P[:, 1].max() + P[:, 1].min()) / 2
pneus = [o for o in malhas if o.material_slots and o.material_slots[0].material and o.material_slots[0].material.name == 'D_tire']
z0 = min(v.co.z for o in pneus for v in o.data.vertices)
for o in malhas: o.data.transform(Matrix.Scale(esc, 4) @ Matrix.Translation((0, -cy, -z0)))

# centro das quatro rodas (pelos pneus): as rodas estão no mesmo material do acabamento preto
T = np.array([v.co[:] for o in pneus for v in o.data.vertices])
rodas = []
for sx in (-1, 1):
    for sy in (-1, 1):
        q = T[(np.sign(T[:, 0]) == sx) & (np.sign(T[:, 1]) == sy)]
        if len(q): rodas.append(((q.max(0) + q.min(0)) / 2, (q[:, 2].max() - q[:, 2].min()) / 2))

# ── materiais das Cartas ────────────────────────────────────────────────────────────────
M = materiais.criar(); mats_extra(M, (0.10, 0.105, 0.11))
Pr = materiais.principled
M['tela'] = Pr('interno_tela', (0.01, 0.012, 0.014), 0.25, emis=(0.05, 0.07, 0.08), forca=0.6)
M['interno'] = Pr('interno', (0.035, 0.035, 0.037), 0.6)
MAPA = {'D_Paint_Color': 'pintura', 'D_Color_2': 'plastico_brilho', 'D_Plastic_S': 'plastico_brilho',
        'D_badges': 'plastico_brilho', 'D_M_Color': 'refletor', 'D_col_plas': 'plastico',
        'D_Plastic': 'plastico', 'D_Plastic_N_2': 'plastico', 'D_glass_Plastic': 'lente_vermelha',
        'D_Light_Emiss': 'led', 'D_tire': 'pneu', 'D_Details': 'tela', 'D_glass': 'vidro'}
def papel(nome, c, n):
    if nome == 'D_glass':
        # o mesmo vidro cobre janelas, faróis e a barra das lanternas: separa pela posição
        if c.y < -1.55 and c.z < 0.95: return 'lente'
        if c.y > 1.75 and c.z < 1.05 and abs(n.z) < 0.8: return 'lente_vermelha'
        return 'vidro'
    if nome == 'D_Plastic':
        for centro, r in rodas:                       # rodas: o que está dentro do pneu
            if math.hypot(c.y - centro[1], c.z - centro[2]) < r * 0.82 and abs(c.x) > abs(centro[0]) - 0.16:
                return 'roda'
        return 'plastico'
    return MAPA.get(nome, 'interno')
for o in malhas:
    antigos = [s.material.name if s.material else '' for s in o.material_slots]
    novos = {}
    for f in o.data.polygons:
        p = papel(antigos[f.material_index] if antigos else '', f.center, f.normal)
        if p not in novos: novos[p] = len(novos)
        f.material_index = 1000 + novos[p]          # provisório (não colide com os antigos)
    o.data.materials.clear()
    for p in sorted(novos, key=novos.get): o.data.materials.append(M[p])
    for f in o.data.polygons: f.material_index -= 1000

# ── emblemas: apaga as letras e logos soltos (ilhas pequenas) na frente e na traseira ──
REGIOES = [(-0.30, 0.30, -2.3, -1.85, 0.75, 0.95),      # logo entre os faróis
           (-0.80, 0.80, 1.78, 2.3, 0.70, 1.12)]       # logo, "EV", nome e escrita na lanterna
PRESERVA = {'pintura', 'lente', 'lente_vermelha', 'led', 'vidro', 'refletor'}
apagadas = 0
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
        P = np.array([c.co[:] for c in comp]); lo, hi = P.min(0), P.max(0)
        if max(hi - lo) > 0.25: continue
        mats = {o.data.materials[f.material_index].name for c in comp for f in c.link_faces}
        if mats & {M[k].name for k in PRESERVA}: continue
        if any(lo[0] >= r[0] and hi[0] <= r[1] and lo[1] >= r[2] and hi[1] <= r[3] and lo[2] >= r[4] and hi[2] <= r[5]
               for r in REGIOES):
            lixo += comp; apagadas += 1
    bmesh.ops.delete(bm, geom=lixo, context='VERTS')
    bm.to_mesh(o.data); bm.free()
print('emblemas apagados', apagadas)

# ── nome DELF em relevo na tampa traseira ───────────────────────────────────────────────
for o in malhas: o.data.update()
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
y_tras = max(v.co.y for o in malhas for v in o.data.vertices)
ok, loc, nor, *_ = sc.ray_cast(dg, Vector((0, y_tras + 1, 0.92)), Vector((0, -1, 0)))
txt = bpy.data.curves.new('delf', 'FONT'); txt.body = 'DELF'
txt.font = bpy.data.fonts.load(FONTE); txt.align_x = 'CENTER'; txt.align_y = 'CENTER'
txt.size = 0.085; txt.space_character = 1.5; txt.extrude = 0.004
nome = bpy.data.objects.new('delf', txt); sc.collection.objects.link(nome)
nome.location = (loc.x, loc.y + 0.005, loc.z)
nome.rotation_euler = (Vector((0, 0, 1)).rotation_difference(nor).to_euler())
nome.rotation_euler.rotate_axis('Z', math.pi)
txt.materials.append(M['cromo'])
bpy.context.view_layer.objects.active = nome; nome.select_set(True)
bpy.ops.object.convert(target='MESH')

for o in bpy.context.scene.objects:
    if o.type == 'MESH':
        o.name = 'delf_' + (o.data.materials[0].name if o.data.materials and o.data.materials[0] else 'peca')
        o.data.name = o.name
for m in list(bpy.data.materials):
    if m.users == 0 and m.name != 'pintura': bpy.data.materials.remove(m)
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
M['pintura'].use_fake_user = True
estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
P = np.array([v.co[:] for o in bpy.data.objects if o.name.startswith('delf_') for v in o.data.vertices])
print('ok', len([o for o in bpy.data.objects if o.name.startswith('delf_')]), 'peças', 'rodas', len(rodas),
      'caixa', P.min(0).round(2), P.max(0).round(2), 'tampa', tuple(round(x, 3) for x in loc), ok)
