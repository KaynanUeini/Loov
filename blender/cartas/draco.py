# Draco: o stock car das Cartas (carta Lendária, vermelho). Monta o carro_loov.blend a partir
# do modelo de base "NASCAR Chevrolet Monte Carlo SS" de drcrazzie (Sketchfab, licença
# CC BY 4.0 — o crédito aparece na carta), com a pintura repintada pelo draco_adesivos.py:
#  - o arquivo traz dois carros (vermelho e preto): fica só o vermelho;
#  - textura da carroceria trocada (sem nenhuma marca real nem o número original: nº 77,
#    TORVEX e outros patrocinadores inventados) e a de baixo sem o nome do pneu;
#  - materiais com nomes neutros; peças soltas, com a transformação aplicada;
#  - eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso:
#   1) blender -b -P draco.py -- <modelo.glb> tri <saída>/tri.npy
#        → triângulos da carroceria (posição 3D já girada + UV) pro draco_adesivos.py
#   2) python3 draco_adesivos.py <pasta Image_N.png> <saída>/tri.npy <pasta texturas>
#        (Image_N = imagens embutidas no GLB, na ordem do arquivo)
#   3) blender -b -P draco.py -- <modelo.glb> <pasta texturas> <saída>  → <saída>/carro_loov.blend
import sys, os
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy
import numpy as np
from mathutils import Matrix, Vector
import estudio

args = sys.argv[sys.argv.index('--') + 1:]
GLB = os.path.abspath(args[0])
GIRO = Matrix.Rotation(0.611, 4, 'Z')       # o carro vem torto no arquivo: assim a frente fica em -y
CENTRO = Vector((1.95, 1.248, 0))           # meio do carro depois do giro

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)

if args[1] == 'tri':
    o = bpy.data.objects['Dale_Red_Body_0']
    me = o.data; me.calc_loop_triangles(); uv = me.uv_layers.active.data; mw = GIRO @ o.matrix_world
    T = [[*[c for v in t.vertices for c in (mw @ me.vertices[v].co)], *[c for l in t.loops for c in uv[l].uv]]
         for t in me.loop_triangles]
    np.save(args[2], np.array(T)); print('tri', len(T)); sys.exit(0)

TEX, SAIDA = os.path.abspath(args[1]), os.path.abspath(args[2])
os.makedirs(SAIDA, exist_ok=True)

# só o carro vermelho (as peças do outro terminam em ".001")
MANTER = ('Dale_Red_Body_0', 'Dale_Red_Undercarriage_0', 'Dale_Red_Interior_0',
          'Dale_Red_InteriorWalls_0', 'Dale_Red_Glass_0')
for o in list(bpy.data.objects):
    if o.type == 'MESH' and o.name not in MANTER:
        bpy.data.objects.remove(o, do_unlink=True)
for o in [o for o in bpy.data.objects if o.type == 'MESH']:
    mw = GIRO @ o.matrix_world; o.parent = None
    o.data.transform(mw); o.matrix_world = Matrix.Identity(4)
for o in [o for o in bpy.data.objects if o.type != 'MESH']:
    bpy.data.objects.remove(o, do_unlink=True)

# no chão e no meio
zmin = min(v.co.z for o in bpy.data.objects for v in o.data.vertices)
for o in bpy.data.objects:
    o.data.transform(Matrix.Translation(-CENTRO - Vector((0, 0, zmin))))

NOMES = {'Body': 'carroceria', 'Undercarriage': 'chassi', 'Interior': 'interno',
         'InteriorWalls': 'interno_paredes', 'Glass': 'vidro_janelas'}
# (material, entrada do Principled que a imagem alimenta) → arquivo repintado
TROCA = {('Body', 'Base Color'): 'carroceria.png', ('Undercarriage', 'Base Color'): 'baixo.png',
         ('Body', 'Specular IOR Level'): 'especular.png', ('Undercarriage', 'Specular IOR Level'): 'baixo_especular.png'}

def textura_de(entrada):
    no = entrada.links[0].from_node if entrada.links else None
    while no is not None and no.type != 'TEX_IMAGE':
        no = no.inputs[0].links[0].from_node if no.inputs and no.inputs[0].links else None
    return no

for mat in list(bpy.data.materials):
    if mat.name not in NOMES: continue
    bsdf = mat.node_tree.nodes.get('Principled BSDF') if mat.node_tree else None
    for (nome, entrada), arq in TROCA.items():
        if nome != mat.name or bsdf is None: continue
        no = textura_de(bsdf.inputs[entrada])
        if no is None: print('sem textura em', nome, entrada); continue
        cs = no.image.colorspace_settings.name
        no.image = bpy.data.images.load(os.path.join(TEX, arq), check_existing=True)
        no.image.colorspace_settings.name = cs
        no.image.name = NOMES[mat.name] + '_' + ('cor' if entrada == 'Base Color' else 'especular')
    mat.name = NOMES[mat.name]
# a carroceria usa o alfa da textura só pra recortar a tela da janela: vira recorte
# (máscara, 1 − (alfa < 0,3)) em vez de transparência, senão no navegador a lataria
# inteira entra na fila dos transparentes e se desenha na ordem errada
m = bpy.data.materials['carroceria']; nt = m.node_tree; bsdf = nt.nodes['Principled BSDF']
if bsdf.inputs['Alpha'].links:
    origem = bsdf.inputs['Alpha'].links[0].from_socket
    menor = nt.nodes.new('ShaderNodeMath'); menor.operation = 'LESS_THAN'; menor.inputs[1].default_value = 0.3
    um = nt.nodes.new('ShaderNodeMath'); um.operation = 'SUBTRACT'; um.inputs[0].default_value = 1.0
    nt.links.new(origem, menor.inputs[0]); nt.links.new(menor.outputs[0], um.inputs[1])
    nt.links.new(um.outputs[0], bsdf.inputs['Alpha'])
for im in list(bpy.data.images):
    if im.users == 0: bpy.data.images.remove(im)
for im in bpy.data.images:                      # nomes neutros também nas imagens
    if im.name.startswith('Image_'): im.name = 'draco_' + im.name.split('_')[1]

# os scripts das Cartas trocam a cor do material "pintura": o Draco tem a pintura na
# textura, então existe um "pintura" sem uso só pra eles não falharem
if 'pintura' not in bpy.data.materials:
    p = bpy.data.materials.new('pintura'); p.use_nodes = True; p.use_fake_user = True

for o in bpy.data.objects:
    o.name = 'draco_' + o.data.materials[0].name; o.data.name = o.name

estudio.construir()
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
lo = [min(v.co[i] for o in bpy.data.objects if o.type == 'MESH' for v in o.data.vertices) for i in range(3)]
hi = [max(v.co[i] for o in bpy.data.objects if o.type == 'MESH' for v in o.data.vertices) for i in range(3)]
print('ok caixa', [round(x, 3) for x in lo], [round(x, 3) for x in hi])
