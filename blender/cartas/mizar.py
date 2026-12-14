# Mizar: o sedã clássico das Cartas (carta Rara; celeste, vermelho e verde, os três com a
# saia branca). Monta o carro_loov.blend a partir do modelo de base "Beetle/Fusca
# (Version 1)" de soujagah (Sketchfab, licença CC BY 4.0 — o crédito fica na página de
# créditos), com as texturas preparadas pelo mizar_texturas.py:
#  - comprimento real (4,08 m), frente em -y, x pra direita, z pra cima, pneus no chão;
#  - sem o emblema da tampa do motor e sem placas (malhas próprias, saem inteiras);
#  - a pintura (que no original é textura) vira o material "pintura" das Cartas: cada face
#    cuja textura é a pintura azul (máscara do mizar_texturas.py, amostrada em pontos do
#    triângulo) passa pra ele, e os scripts das Cartas trocam a cor como em todo carro;
#  - os vidros (pedaços com alfa na textura) passam pro vidro fumê das Cartas
#    ("vidro_escuro_liso": as normais do modelo são boas, o Showroom 3D usa as dele);
#  - o resto fica com as texturas do modelo, sem transparência, em materiais com nomes
#    neutros que dizem o que é a peça (cromo_, branco_, plastico_): o .glb do mapa usa
#    esses prefixos pra dar a cor certa sem textura.
# Uso: blender -b -P mizar.py -- <modelo.glb> <pasta texturas do mizar_texturas.py> <saída>
#   → <saída>/carro_loov.blend
import sys, os
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh
import numpy as np
from mathutils import Matrix, Vector
import estudio, materiais

args = sys.argv[sys.argv.index('--') + 1:]
GLB, TEX, SAIDA = (os.path.abspath(x) for x in args[:3])
os.makedirs(SAIDA, exist_ok=True)
COMPRIMENTO = 4.08

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
malhas = [o for o in bpy.data.objects if o.type == 'MESH']
for o in malhas:
    mw = o.matrix_world.copy(); o.parent = None
    if o.data.users > 1: o.data = o.data.copy()
    o.data.transform(mw); o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o, do_unlink=True)

# ── tamanho real, frente em -y (no arquivo ela está em +y), centro no meio, chão em z = 0
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
lo, hi = P.min(0), P.max(0)
M = (Matrix.Rotation(np.pi, 4, 'Z') @ Matrix.Scale(COMPRIMENTO / (hi[1] - lo[1]), 4)
     @ Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))
for o in malhas: o.data.transform(M)

# ── emblema da tampa do motor: peças soltas no meio da tampa, saem todas ───────────────
EMBLEMA = lambda c: abs(c.x) < 0.045 and 1.575 < c.y < 1.635 and 0.88 < c.z < 0.96
o = bpy.data.objects['Rear_3_0']; bm = bmesh.new(); bm.from_mesh(o.data)
fora = [f for f in bm.faces if EMBLEMA(f.calc_center_median())]
bmesh.ops.delete(bm, geom=fora, context='FACES'); bm.to_mesh(o.data); bm.free()
print('emblema: faces removidas', len(fora))

# ── sem placas: as duas (frente, no para-choque, e traseira, na tampa) saem inteiras ─────
PLACAS = [('Main_3_0', lambda c: abs(c.x) < 0.19 and -2.025 < c.y < -2.0 and 0.365 < c.z < 0.5),
          ('Rear_3_0', lambda c: abs(c.x) < 0.19 and 1.70 < c.y < 1.76 and 0.645 < c.z < 0.765)]
for nome, dentro in PLACAS:
    o = bpy.data.objects[nome]; bm = bmesh.new(); bm.from_mesh(o.data)
    fora = [f for f in bm.faces if all(dentro(v.co) for v in f.verts)]
    bmesh.ops.delete(bm, geom=fora, context='FACES'); bm.to_mesh(o.data); bm.free()
    print('placa', nome, 'faces removidas', len(fora))

# ── texturas novas (sem o azul) e sem transparência ─────────────────────────────────────
COR = {'material': 0, 'material_1': 3, 'material_2': 6, 'material_3': 9}
METAL = {'material': 1, 'material_1': 4, 'material_2': 7, 'material_3': 10}
for nome, k in COR.items():
    m = bpy.data.materials[nome]; nt = m.node_tree; b = nt.nodes['Principled BSDF']
    no = b.inputs['Base Color'].links[0].from_node
    no.image = bpy.data.images.load(os.path.join(TEX, f'Image_{k}.png'))
    no.image.name = f'mizar_{k}'
    for l in list(b.inputs['Alpha'].links): nt.links.remove(l)
    b.inputs['Alpha'].default_value = 1.0
    if hasattr(m, 'surface_render_method'): m.surface_render_method = 'DITHERED'

def Image_np(caminho):
    """PNG → array (linhas de baixo pra cima, como o UV do Blender), valores 0..1."""
    im = bpy.data.images.load(caminho, check_existing=False)   # cópia só pra leitura
    w, h = im.size; a = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(a)
    bpy.data.images.remove(im)
    return a.reshape(h, w, 4)

MASC = {n: Image_np(os.path.join(TEX, f'mascara_{k}.png'))[..., 0] > 0.5 for n, k in COR.items()}
ALFA = {n: Image_np(os.path.join(TEX, f'vidro_{k}.png'))[..., 0] > 0.5 for n, k in COR.items()}
RGB = {n: Image_np(os.path.join(TEX, f'Image_{k}.png'))[..., :3] for n, k in COR.items()}
MET = {n: Image_np(os.path.join(TEX, f'Image_{k}.png'))[..., 2] for n, k in METAL.items()}
# o alfa só vale nos materiais que usavam transparência (vidros)
ALFA['material'][:] = False; ALFA['material_3'][:] = False

# pontos de amostra dentro de cada triângulo (coordenadas baricêntricas)
B = np.array([(i, j, 6 - i - j) for i in range(7) for j in range(7 - i)], float)
B = (B + 1 / 3) / (6 + 1)          # afasta das bordas
B /= B.sum(1, keepdims=True)

Mt = materiais.criar()
PINTURA = Mt['pintura']
VIDRO = Mt['vidro']
bv = VIDRO.node_tree.nodes['Principled BSDF']
bv.inputs['Roughness'].default_value = 0.08; bv.inputs['Coat Weight'].default_value = 0.0
bv.inputs['Specular IOR Level'].default_value = 0.3
VIDRO.name = 'vidro_escuro_liso'
# cópias dos materiais texturizados com o nome da peça (mesmos nós e imagens)
copias = {}
def classe(nome_mat, tipo):
    chave = (nome_mat, tipo)
    if chave not in copias:
        c = bpy.data.materials[nome_mat].copy(); c.name = f'{tipo}_mizar{COR[nome_mat]}'
        copias[chave] = c
    return copias[chave]

cont = {}
for o in malhas:
    me = o.data; uv = me.uv_layers.active.data; me.calc_loop_triangles()
    acum = {}
    for t in me.loop_triangles:
        nome = me.materials[t.material_index].name
        if nome not in COR: continue
        u = np.array([uv[l].uv[:] for l in t.loops]); u -= np.floor(u.mean(0))
        p = B @ u
        x = np.clip((p[:, 0] % 1) * 1024, 0, 1023).astype(int); y = np.clip((p[:, 1] % 1) * 1024, 0, 1023).astype(int)
        a = acum.setdefault(t.polygon_index, [nome, 0, 0, 0, 0, np.zeros(3), 0])
        a[1] += MASC[nome][y, x].sum(); a[2] += ALFA[nome][y, x].sum(); a[3] += MET[nome][y, x].sum()
        a[5] += RGB[nome][y, x].sum(0); a[6] += len(x)
    novos = list(me.materials)
    def slot(mat):
        if mat.name not in [m.name for m in novos]: novos.append(mat)
        return [m.name for m in novos].index(mat.name)
    idx = {}
    for pi, (nome, az, al, mt, _, soma, n) in acum.items():
        if al / n >= 0.5: alvo = VIDRO
        elif az / n >= 0.5: alvo = PINTURA
        else:
            cor = soma / n; lum = cor.mean()
            tipo = 'cromo' if mt / n > 0.5 else ('branco' if lum > 0.55 else 'plastico')
            alvo = classe(nome, tipo)
        idx[pi] = alvo; cont[alvo.name] = cont.get(alvo.name, 0) + 1
    for mat in set(idx.values()):
        if mat.name not in [m.name for m in me.materials]: me.materials.append(mat)
    nomes = [m.name for m in me.materials]
    for pi, mat in idx.items(): me.polygons[pi].material_index = nomes.index(mat.name)
print('faces por material:', dict(sorted(cont.items())))

# materiais antigos sem uso saem dos objetos e do arquivo
for o in malhas:
    usados = {p.material_index for p in o.data.polygons}
    for i in sorted(range(len(o.data.materials)), reverse=True):
        if i not in usados: o.data.materials.pop(index=i)
for m in list(bpy.data.materials):
    if m.users == 0: bpy.data.materials.remove(m)
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
for i, o in enumerate(sorted(malhas, key=lambda o: o.name)):
    o.name = f'mizar_{i:02d}'; o.data.name = o.name

estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
P = np.array([v.co[:] for o in malhas for v in o.data.vertices])
print('ok caixa', P.min(0).round(3), P.max(0).round(3))
