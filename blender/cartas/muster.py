# Muster: o muscle car de 1970 das Cartas (carta Lendária, laranja e preto). Monta o
# carro_loov.blend a partir de um modelo de base do Sketchfab (.blend; autor e licença
# ficam na página /creditos), com mudanças pra virar um carro nosso:
#  - sem os emblemas e letreiros da marca e do modelo (frente, traseira, laterais, grade)
#    e sem a escrita da tampa de combustível;
#  - placa nossa (preta com "LOOV" em amarelo) no lugar da placa real;
#  - materiais das Cartas (pintura trocável, cromo, vidro fumê, lanternas...), com o teto
#    de vinil preto e uma faixa preta no capô, à moda da época mas desenho nosso;
#  - nomes neutros nas peças.
# Eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso: blender -b -P muster.py -- <modelo.blend> <pasta de saída>  → <saída>/carro_loov.blend
import sys, os, math
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh
import numpy as np
from mathutils import Vector, Matrix
from PIL import Image, ImageDraw, ImageFont
import materiais, estudio
from carro_loov import mats_extra

ORIGEM, SAIDA = sys.argv[sys.argv.index('--') + 1:][:2]
os.makedirs(SAIDA, exist_ok=True)
COMPRIMENTO = 4.86                                    # m (medida pública do cupê de 1970)
F = '/usr/share/fonts/truetype/'
FONTE = next((os.path.join(r, f) for r, _, fs in os.walk(F) for f in fs if f.lower().startswith('dejavusans-bold')), None)

bpy.ops.wm.open_mainfile(filepath=ORIGEM, load_ui=False)
sc = bpy.context.scene
# o arquivo vem com composição própria (brilho/glare e fundo opaco): desliga, pra os renders
# das Cartas saírem com fundo transparente e a mesma luz dos outros carros
sc.use_nodes = False; sc.render.use_compositing = False

# ── fora: emblemas e letreiros da marca/modelo, câmeras e luzes do arquivo ─────────────
FORA = ('ChallengerLogo', 'DogdeLogo', 'RT', 'FuelText')
for o in list(bpy.data.objects):
    if o.type != 'MESH' or o.name.startswith(FORA):
        bpy.data.objects.remove(o, do_unlink=True)

# ── malhas finais: aplica espelho/subdivisão (nível de viewport, pra não pesar) ────────
dg = bpy.context.evaluated_depsgraph_get()
malhas = []
for o in list(bpy.data.objects):
    for m in o.modifiers:
        if m.type == 'SUBSURF': m.levels = min(m.levels, 1)
dg = bpy.context.evaluated_depsgraph_get()
for o in list(bpy.data.objects):
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    me.transform(o.matrix_world)
    novo = bpy.data.objects.new(o.name, me); sc.collection.objects.link(novo)
    nome = o.name; bpy.data.objects.remove(o, do_unlink=True); novo.name = nome
    malhas.append(novo)

# ── escala e posição: comprimento real, centro no meio do entre-eixos, pneus no chão ────
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
esc = COMPRIMENTO / (P[:, 1].max() - P[:, 1].min())
cy = (P[:, 1].max() + P[:, 1].min()) / 2
pneus = [o for o in malhas if o.name.startswith('Tire')]
z0 = min(v.co.z for o in pneus for v in o.data.vertices)
M = Matrix.Scale(esc, 4) @ Matrix.Translation((0, -cy, -z0))
for o in malhas: o.data.transform(M)

# ── placa nossa: preta com LOOV em amarelo (o padrão das placas antigas, sem estado) ────
def placa_img(caminho):
    W, H = 1000, 500
    im = Image.new('RGB', (W, H), (14, 14, 16)); d = ImageDraw.Draw(im)
    d.rounded_rectangle((18, 18, W - 18, H - 18), 26, outline=(70, 70, 72), width=6)
    f = ImageFont.truetype(FONTE, 250) if FONTE else ImageFont.load_default()
    d.text((W / 2, H / 2 + 20), 'LOOV', font=f, fill=(226, 172, 52), anchor='mm')
    f2 = ImageFont.truetype(FONTE, 54) if FONTE else ImageFont.load_default()
    d.text((W / 2, 78), '· · ·  70  · · ·', font=f2, fill=(226, 172, 52), anchor='mm')
    im.save(caminho)
placa = os.path.join(SAIDA, 'placa_muster.png'); placa_img(placa)
nova = bpy.data.images.load(placa); nova.name = 'placa_muster'
for m in bpy.data.materials:
    for n in (m.node_tree.nodes if m.node_tree else []):
        if n.type == 'TEX_IMAGE' and n.image and n.image.name.lower().startswith('lic'): n.image = nova

# ── materiais das Cartas ────────────────────────────────────────────────────────────────
Mt = materiais.criar(); mats_extra(Mt, (0.75, 0.16, 0.005))
P_ = materiais.principled
Mt['vinil'] = P_('plastico_vinil', (0.014, 0.014, 0.015), 0.62)               # teto de vinil preto
Mt['interno'] = P_('interno', (0.03, 0.03, 0.032), 0.6)
Mt['faixa'] = P_('plastico_faixa', (0.012, 0.012, 0.013), 0.32, coat=1.0)        # faixa do capô
MAPA = {'Body': 'pintura', 'Chrome': 'cromo', 'BlackMetal': 'plastico', 'BlackPlastic': 'plastico',
        'black': 'interno', 'Leather': 'vinil', 'Glass': 'vidro', 'Lens': 'lente', 'FrontLight': 'refletor',
        'GrillMetal': 'grade', 'Mirror': 'espelho', 'Nip': 'plastico', 'OrangeGlass': 'ambar',
        'RearLights': 'lente_vermelha', 'RedPlastic': 'lanterna_interna', 'Rim': 'roda',
        'Rubber': 'borracha', 'tire': 'pneu', 'WhitePlastic': 'lente'}
for o in malhas:
    for s in o.material_slots:
        if s.material and s.material.name in MAPA: s.material = Mt[MAPA[s.material.name]]
lic = bpy.data.materials.get('License')
if lic: lic.name = 'placa_muster'

# ── faixa preta no capô: duas faixas largas paralelas (desenho nosso) ──────────────────
capo = bpy.data.objects['Hood']
pint = [i for i, s in enumerate(capo.material_slots) if s.material is Mt['pintura']][0]
capo.data.materials.append(Mt['faixa']); fi = len(capo.data.materials) - 1
for f in capo.data.polygons:
    c = f.center
    if f.material_index == pint and 0.10 < abs(c.x) < 0.34: f.material_index = fi

for o in malhas:
    o.data.update()
    o.name = 'muster_' + (o.data.materials[0].name if o.data.materials and o.data.materials[0] else 'peca')
    o.data.name = o.name

# limpa o que veio do arquivo e não é mais usado (luzes, mundo, materiais e imagens antigos)
for m in list(bpy.data.materials):
    if m.users == 0: bpy.data.materials.remove(m)
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
Mt['pintura'].use_fake_user = True
estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
print('ok', len(malhas), 'peças', sum(len(o.data.polygons) for o in malhas), 'faces',
      'caixa', P.min(0).round(2), P.max(0).round(2))
