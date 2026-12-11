# Exporta o carro das Cartas (carro_loov.blend, o mesmo modelo detalhado dos renders)
# para o Showroom 3D em tempo real do site: tira o estúdio, aplica os modificadores,
# junta as peças num objeto só (um desenho por material) e grava um .glb.
# A pintura sai com o nome "pintura", e o site troca a cor dela sem precisar de outro arquivo.
# Uso: blender -b -P exporta_showroom.py -- <pasta com carro_loov.blend> <saida.glb>
# Depois: gltfpack -i saida.glb -o final.glb -cc (compressão meshopt + quantização)
# Carro com adesivos (texturas, ex.: o F1): use <saida.gltf>. Sai .gltf + .bin + PNGs
# separados e o gltfpack roda com -tr (o .glb final aponta pros PNGs ao lado dele).
# Assim o navegador baixa as imagens como arquivo normal: imagem embutida no .glb vira
# blob:, que a política de segurança do site (connect-src/img-src) não libera.
import sys, os, bpy
from mathutils import Vector

args = sys.argv[sys.argv.index('--') + 1:]
pasta, destino = os.path.abspath(args[0]), os.path.abspath(args[1])
bpy.ops.wm.open_mainfile(filepath=os.path.join(pasta, 'carro_loov.blend'))
sc = bpy.context.scene

# estúdio, luzes e câmeras ficam de fora (o site monta o próprio estúdio)
estudio = lambda o: o.name.startswith(('infinity_cove', 'ring_light', 'softbox')) or o.type in ('LIGHT', 'CAMERA')
for o in [o for o in bpy.data.objects if estudio(o)]:
    bpy.data.objects.remove(o, do_unlink=True)

# malhas finais (com modificadores aplicados) num objeto só
dg = bpy.context.evaluated_depsgraph_get()
pecas = []
for o in [o for o in bpy.data.objects if o.type == 'MESH' and o.visible_get() and not o.hide_render]:
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=False, depsgraph=dg)
    me.transform(o.matrix_world)
    novo = bpy.data.objects.new('p_' + o.name, me); sc.collection.objects.link(novo)
    pecas.append(novo)
for o in [o for o in bpy.data.objects if o not in pecas]:
    bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action='DESELECT')
for o in pecas: o.select_set(True)
bpy.context.view_layer.objects.active = pecas[0]
bpy.ops.object.join()
carro = bpy.context.view_layer.objects.active; carro.name = 'carro'

# centro da caixa em x/y = 0 e chão em z = 0 (o site gira o carro em volta desse eixo)
pts = [Vector(c) for c in carro.bound_box]
cx = (min(p.x for p in pts) + max(p.x for p in pts)) / 2
cy = (min(p.y for p in pts) + max(p.y for p in pts)) / 2
z0 = min(p.z for p in pts)
carro.data.transform(__import__('mathutils').Matrix.Translation((-cx, -cy, -z0)))

# materiais sem uso saem; vértices duplicados se juntam (arquivo menor)
# SEM_JUNTAR=1 pula a junção: em malhas importadas com normais próprias (ex.: o Delf, de USDZ)
# juntar os vértices estraga as normais e a lataria fica manchada no site
carro.data.materials.update()
if not os.environ.get('SEM_JUNTAR'):
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=0.0001); bpy.ops.object.mode_set(mode='OBJECT')
usados = {p.material_index for p in carro.data.polygons}
for i in sorted(range(len(carro.data.materials)), reverse=True):
    if i not in usados: carro.data.materials.pop(index=i)

carro.data.calc_loop_triangles()
print('triângulos', len(carro.data.loop_triangles), 'materiais', [m.name for m in carro.data.materials if m])
separado = destino.endswith('.gltf')
bpy.ops.export_scene.gltf(filepath=destino, export_format='GLTF_SEPARATE' if separado else 'GLB', use_selection=False,
                          export_apply=True, export_yup=True, export_texcoords=True,
                          export_normals=True, export_materials='EXPORT', export_cameras=False,
                          export_lights=False, export_animations=False)
print('gravado', destino, os.path.getsize(destino))
