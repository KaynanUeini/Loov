# Versão leve do Polo para o app (three.js): modificadores aplicados, subdivisão menor,
# sem estúdio/casca/cortadores, frente virada para +X (mesma orientação do hatch.glb antigo).
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, math
import casca, superficie, paineis, materiais, detalhes, rodas

destino = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
guia = casca.criar_guia(); S = superficie.Superficie(guia)
M = materiais.criar()
obs = paineis.construir(S, guia, M)
detalhes.construir(S, guia, M, obs)
rodas.construir(M)
# subdivisão mais leve para a web
for ob in bpy.data.objects:
    for m in ob.modifiers:
        if m.type == 'SUBSURF' and ob.name != 'Guide_Mesh':
            m.levels = m.render_levels = 1 if ob.name.startswith(('roda', 'retrovisor', 'macaneta', 'aerofolio')) or 'raios' in ob.name else min(m.levels, 1)
# materiais: sem reflexo de ambiente no mapa, metal escuro fica preto -> pintura menos metálica
b = M['pintura'].node_tree.nodes['Principled BSDF']; b.inputs['Metallic'].default_value = 0.15; b.inputs['Roughness'].default_value = 0.32
for k in ('roda', 'disco', 'cromo', 'refletor'):
    M[k].node_tree.nodes['Principled BSDF'].inputs['Metallic'].default_value = 0.5
# curvas/textos viram malha; tira o que não é carro
dg = bpy.context.evaluated_depsgraph_get()
fora = {'Guide_Mesh'} | {o.name for o in bpy.data.collections['Recortes'].objects}
for ob in list(bpy.data.objects):
    if ob.name in fora: bpy.data.objects.remove(ob); continue
raiz = bpy.data.objects.new('polo2019', None); bpy.context.scene.collection.objects.link(raiz)
raiz.rotation_euler = (0, 0, math.pi / 2)   # frente (-Y) -> +X
for ob in bpy.data.objects:
    if ob is not raiz and ob.parent is None: ob.parent = raiz
for ob in bpy.data.objects:
    if ob.type in ('CURVE', 'FONT'):
        with bpy.context.temp_override(active_object=ob, selected_objects=[ob], selected_editable_objects=[ob], object=ob):
            bpy.ops.object.convert(target='MESH')
bpy.ops.export_scene.gltf(filepath=destino, export_format='GLB', export_apply=True, export_yup=True,
                          export_texcoords=False, export_normals=True, export_cameras=False, export_lights=False)
tris = sum(len(o.evaluated_get(bpy.context.evaluated_depsgraph_get()).data.loop_triangles) for o in bpy.data.objects if o.type == 'MESH')
print('GLB', destino, os.path.getsize(destino) // 1024, 'KB')
