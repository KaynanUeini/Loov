# Capella: a picape de aço das Cartas (carta Lendária). Monta o carro_loov.blend a partir
# do modelo de base "Tesla Cybertruck" de TAIGA-ZOE (Sketchfab, licença CC-BY-4.0 — o
# crédito fica na página /creditos), com mudanças pra virar um carro nosso:
#  - sem placa: a peça da placa de trás sai inteira (e o letreiro some da textura);
#  - tela do painel: a foto da tela original vira uma tela genérica nossa;
#  - pneu: sem o letreiro do flanco;
#  - barra de luz da frente dividida em dois faróis (vão no meio), traseira idem;
#  - postura off-road: rodas 6% maiores e carroceria 7 cm mais alta;
#  - aço escovado mais claro (o original saía quase preto no estúdio);
#  - nome CAPELLA em relevo na tampa da caçamba;
#  - teto de aço (o painel de vidro sobre a cabine) e sem as setas âmbar da frente;
#  - materiais com nomes neutros.
# Eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso: blender -b -P capella.py -- <modelo.usdz> <pasta de saída>  → <saída>/carro_loov.blend
import sys, os, math, zipfile, tempfile
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh
import numpy as np
from mathutils import Vector, Matrix
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import estudio

args = sys.argv[sys.argv.index('--') + 1:]
USDZ, SAIDA = os.path.abspath(args[0]), os.path.abspath(args[1])
TEX = os.path.join(SAIDA, 'tex'); os.makedirs(TEX, exist_ok=True)
COMPRIMENTO = 5.68                      # m (medida pública da picape)
ESC_RODA, ELEVA = 1.06, 0.07
F = '/usr/share/fonts/opentype/inter/'
LIME = (175, 255, 45)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=USDZ)
malhas = [o for o in bpy.context.scene.objects if o.type == 'MESH']

# ── posição: no arquivo ele vem deitado, fora de escala e com a frente em -x ────────────
raiz = bpy.data.objects.new('raiz', None); bpy.context.scene.collection.objects.link(raiz)
for o in [o for o in bpy.context.scene.objects if o.parent is None and o is not raiz]:
    mw = o.matrix_world.copy(); o.parent = raiz; o.matrix_world = mw
def caixa(obs):
    return np.array([o.matrix_world @ Vector(c) for o in obs for c in o.bound_box])
pneus = [o for o in malhas if any(m and m.name == 'Tire' for m in o.data.materials)]
P, T = caixa(malhas), caixa(pneus)
esc = COMPRIMENTO / (P[:, 0].max() - P[:, 0].min())
raiz.matrix_world = (Matrix.Rotation(math.pi / 2, 4, 'Z') @ Matrix.Scale(esc, 4)
                     @ Matrix.Translation((-(P[:, 0].max() + P[:, 0].min()) / 2, 0, -T[:, 2].min())))
bpy.context.view_layer.update()
# tira a hierarquia (cada peça solta, transformação aplicada na malha)
for o in malhas:
    mw = o.matrix_world.copy(); o.parent = None
    if o.data.users > 1: o.data = o.data.copy()
    o.data.transform(mw); o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.context.scene.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o, do_unlink=True)

# ── postura off-road: rodas maiores (escala no centro de cada eixo) e carroceria mais alta ─
for o in pneus:
    pts = np.array([v.co[:] for v in o.data.vertices])
    cy, cz = (pts[:, 1].max() + pts[:, 1].min()) / 2, (pts[:, 2].max() + pts[:, 2].min()) / 2
    for v in o.data.vertices:
        v.co.y = cy + (v.co.y - cy) * ESC_RODA; v.co.z = cz + (v.co.z - cz) * ESC_RODA
for o in malhas:
    if o not in pneus:
        for v in o.data.vertices: v.co.z += ELEVA
# (a caixa de limites das peças fica velha depois de mexer nos vértices: conta pelos vértices)
z0 = min(v.co.z for o in pneus for v in o.data.vertices)
for o in malhas:
    for v in o.data.vertices: v.co.z -= z0

# ── barras de luz: um vão no meio (vira um par de faróis / lanternas) ─────────────────────
def corta_meio(nome_obj, meia_largura):
    for o in malhas:
        if o.name.startswith(nome_obj):
            bm = bmesh.new(); bm.from_mesh(o.data)
            fora = [f for f in bm.faces if abs(f.calc_center_median().x) < meia_largura]
            bmesh.ops.delete(bm, geom=fora, context='FACES'); bm.to_mesh(o.data); bm.free()
corta_meio('Front_light', 0.32)
corta_meio('Rear_light_002', 0.32)

# ── texturas ─────────────────────────────────────────────────────────────────────────────
pasta = tempfile.mkdtemp()
zipfile.ZipFile(USDZ).extractall(pasta)
def abre(nome): return Image.open(os.path.join(pasta, '0', nome)).convert('RGB')
def salva(im, nome):
    dest = os.path.join(TEX, nome); im.save(dest, quality=90); return dest
# placa: some o letreiro (base e emissivo); a peça da placa sai mais abaixo
im = abre('Bodyl_baseColor.jpg'); d = ImageDraw.Draw(im)
cinza = tuple(int(v) for v in np.median(np.array(im.crop((830, 90, 845, 130))).reshape(-1, 3), axis=0))
d.rectangle((838, 88, 884, 128), fill=cinza)
placa_cor = salva(im, 'carroceria_cor.jpg')
em = abre('Bodyl_emissive.jpg'); ImageDraw.Draw(em).rectangle((820, 40, 1000, 140), fill=(0, 0, 0))
placa_em = salva(em, 'carroceria_emissivo.jpg')
# pneu: some o letreiro do flanco (claro sobre a faixa cinza)
im = abre('Tire_baseColor.jpg'); a = np.array(im).astype(int)
for x0, y0, x1, y1 in ((835, 190, 860, 260), (835, 520, 860, 545)):
    reg = a[y0:y1, x0:x1]; fundo = np.median(reg.reshape(-1, 3), axis=0); claro = reg.max(2) > fundo.max() + 25
    reg[claro] = fundo; a[y0:y1, x0:x1] = reg
pneu_cor = salva(Image.fromarray(a.astype(np.uint8)), 'pneu_cor.jpg')
# tela do painel: tela genérica escura com o mapa da rota e o logo da Loov
im = Image.new('RGB', (512, 512), (14, 16, 18)); d = ImageDraw.Draw(im)
d.rounded_rectangle((18, 40, 494, 472), 18, fill=(22, 25, 28))
for k in range(9): d.line([(40, 90 + k * 40), (470, 70 + k * 40)], fill=(34, 38, 42), width=2)
d.line([(70, 420), (160, 330), (250, 350), (330, 210), (440, 150)], fill=LIME, width=7)
d.ellipse((430, 140, 450, 160), fill=LIME)
f = ImageFont.truetype(F + 'InterDisplay-Bold.otf', 34); d.text((40, 52), 'loov', font=f, fill=(240, 240, 236))
f = ImageFont.truetype(F + 'InterDisplay-Light.otf', 22); d.text((300, 60), '12 min · 4,2 km', font=f, fill=(170, 175, 180))
tela = salva(im, 'tela_cor.jpg')

def troca_imagem(mat, antiga, nova, nao_cor=False):
    for n in mat.node_tree.nodes:
        if n.type == 'TEX_IMAGE' and n.image and n.image.name.startswith(antiga):
            n.image = bpy.data.images.load(nova, check_existing=True)
            if nao_cor: n.image.colorspace_settings.name = 'Non-Color'

NOMES = {'Bodyl': 'carroceria', 'material': 'interno', 'Tire': 'roda_pneu', 'Glass': 'vidro_teto',
         'Glass_3': 'vidro', 'Light_O': 'ambar', 'Light_R': 'lanterna', 'Light_W': 'led', 'Light_B': 'interno_tela'}
for mat in list(bpy.data.materials):
    if mat.name not in NOMES or not mat.node_tree: continue
    b = mat.node_tree.nodes.get('Principled BSDF')
    if mat.name == 'Bodyl':
        troca_imagem(mat, 'Bodyl_baseColor', placa_cor); troca_imagem(mat, 'Bodyl_emissive', placa_em)
        # aço escovado: rugosidade fixa e cor um pouco mais clara (no estúdio escuro ele sumia)
        for l in list(b.inputs['Roughness'].links): mat.node_tree.links.remove(l)
        b.inputs['Roughness'].default_value = 0.3
        mix = mat.node_tree.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'SCREEN'
        mix.inputs['Factor'].default_value = 0.18; mix.inputs['B'].default_value = (0.75, 0.76, 0.78, 1)
        ent = b.inputs['Base Color'].links[0].from_socket
        mat.node_tree.links.new(ent, mix.inputs['A']); mat.node_tree.links.new(mix.outputs['Result'], b.inputs['Base Color'])
    elif mat.name == 'Tire':
        troca_imagem(mat, 'Tire_baseColor', pneu_cor)
    elif mat.name == 'Light_B':
        troca_imagem(mat, 'Light_B_emissive', tela)
    mat.name = NOMES[mat.name]
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)

# ── teto de aço: o painel de vidro sobre a cabine (atrás do topo do para-brisa) e a faixa
# fumê no alto do para-brisa viram aço (no 3D do site o vidro deixava ver os bancos por cima).
# O para-brisa inclinado continua vidro.
aco = bpy.data.materials.new('carroceria_aco'); aco.use_nodes = True
ab = aco.node_tree.nodes['Principled BSDF']
ab.inputs['Base Color'].default_value = (0.62, 0.63, 0.65, 1)
ab.inputs['Metallic'].default_value = 0.6; ab.inputs['Roughness'].default_value = 0.36
for o in malhas:
    if o.type != 'MESH': continue
    idx = {i for i, s in enumerate(o.material_slots) if s.material and s.material.name in ('vidro', 'vidro_teto')}
    if not idx: continue
    mw = o.matrix_world; n3 = mw.to_3x3()
    teto = [f for f in o.data.polygons if f.material_index in idx and
            (o.material_slots[f.material_index].material.name == 'vidro_teto' or
             (abs((n3 @ f.normal).normalized().z) > 0.95 and (mw @ f.center).z > 1.7))]
    if not teto: continue
    o.data.materials.append(aco); ia = len(o.data.materials) - 1
    for f in teto: f.material_index = ia

# ── sem placa: os carros das Cartas não têm placa; a placa de trás é uma peça solta, fina
# (≈35 × 11 cm, ≈7 mm de espessura) no centro do para-choque traseiro, e sai inteira ─────────
def eh_placa(o):
    p = np.array([v.co[:] for v in o.data.vertices])
    if not len(p): return False
    mn, mx = p.min(0), p.max(0)
    return (mx[1] - mn[1] < 0.02 and 0.25 < mx[0] - mn[0] < 0.45 and abs(mx[0] + mn[0]) < 0.05
            and mn[1] > 2.3 and 0.55 < mn[2] and mx[2] < 0.9)
for o in [o for o in malhas if o.type == 'MESH' and eh_placa(o)]:
    print('placa removida', o.name); malhas.remove(o); bpy.data.objects.remove(o, do_unlink=True)

# ── seta âmbar da frente: tirada dos dois lados (no 3D do site só um lado aparecia) ──────
for o in [o for o in malhas if o.type == 'MESH' and o.data.materials and o.data.materials[0]
          and o.data.materials[0].name == 'ambar']:
    malhas.remove(o); bpy.data.objects.remove(o, do_unlink=True)

# ── nome CAPELLA em relevo na tampa da caçamba ─────────────────────────────────────────
for o in malhas: o.data.update()
bpy.context.view_layer.update()
y_tras = max(v.co.y for o in malhas for v in o.data.vertices)
dg = bpy.context.evaluated_depsgraph_get()
ok, loc, nor, *_ = bpy.context.scene.ray_cast(dg, Vector((0, y_tras + 1, 0.98 + ELEVA)), Vector((0, -1, 0)))
txt = bpy.data.curves.new('capella', 'FONT'); txt.body = 'CAPELLA'
txt.font = bpy.data.fonts.load(F + 'InterDisplay-Bold.otf'); txt.align_x = 'CENTER'; txt.align_y = 'CENTER'
txt.size = 0.13; txt.space_character = 1.35; txt.extrude = 0.006
nome = bpy.data.objects.new('capella', txt); bpy.context.scene.collection.objects.link(nome)
nome.location = (loc.x, loc.y + 0.007, loc.z); nome.rotation_euler = (math.radians(90), 0, math.pi)
preto = bpy.data.materials.new('plastico_brilho'); preto.use_nodes = True
pb = preto.node_tree.nodes['Principled BSDF']; pb.inputs['Base Color'].default_value = (0.012, 0.012, 0.014, 1); pb.inputs['Roughness'].default_value = 0.25
txt.materials.append(preto)
bpy.context.view_layer.objects.active = nome; nome.select_set(True)
bpy.ops.object.convert(target='MESH')

for o in bpy.context.scene.objects:
    if o.type == 'MESH':
        o.name = 'capella_' + (o.data.materials[0].name if o.data.materials and o.data.materials[0] else o.name)
        o.data.name = o.name

# os scripts das Cartas trocam a cor do material "pintura": aqui a cor vem da textura
p = bpy.data.materials.new('pintura'); p.use_nodes = True; p.use_fake_user = True
estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
print('ok', len([o for o in bpy.data.objects if o.type == 'MESH']), 'peças')
