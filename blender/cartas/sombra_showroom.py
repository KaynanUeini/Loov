# Sombra de contato do carro para o Showroom 3D do site (assada uma vez no Cycles).
# Vista de cima, ortográfica: o chão é um "shadow catcher" e o carro não aparece
# na câmera, só faz sombra. Sai um PNG preto com transparência (alfa = sombra),
# centrado no mesmo centro da caixa que o exporta_showroom.py usa e com lado =
# 1,5 × a maior medida do carro (o site monta o plano com a mesma conta).
# Uso: blender -b -P sombra_showroom.py -- <pasta com carro_loov.blend> <saida.png>
import sys, os, bpy
from mathutils import Vector

args = sys.argv[sys.argv.index('--') + 1:]
pasta, destino = os.path.abspath(args[0]), os.path.abspath(args[1])
bpy.ops.wm.open_mainfile(filepath=os.path.join(pasta, 'carro_loov.blend'))
sc = bpy.context.scene

estudio = lambda o: o.name.startswith(('infinity_cove', 'ring_light', 'softbox')) or o.type in ('LIGHT', 'CAMERA')
for o in [o for o in bpy.data.objects if estudio(o)]:
    bpy.data.objects.remove(o, do_unlink=True)
malhas = [o for o in bpy.data.objects if o.type == 'MESH' and o.visible_get() and not o.hide_render]
pts = [o.matrix_world @ Vector(c) for o in malhas for c in o.bound_box]
cx = (min(p.x for p in pts) + max(p.x for p in pts)) / 2
cy = (min(p.y for p in pts) + max(p.y for p in pts)) / 2
z0 = min(p.z for p in pts)
lado = max(max(p.x for p in pts) - min(p.x for p in pts), max(p.y for p in pts) - min(p.y for p in pts)) * 1.5
for o in malhas: o.visible_camera = False      # o carro só faz sombra

bpy.ops.mesh.primitive_plane_add(size=lado, location=(cx, cy, z0))
chao = bpy.context.active_object; chao.is_shadow_catcher = True

# luz: céu branco (sombra suave de oclusão) + um painel grande em cima (núcleo mais escuro)
w = bpy.data.worlds.new('ceu'); sc.world = w; w.use_nodes = True
w.node_tree.nodes['Background'].inputs['Color'].default_value = (1, 1, 1, 1)
w.node_tree.nodes['Background'].inputs['Strength'].default_value = 1.0
luz = bpy.data.lights.new('topo', 'AREA'); luz.size = 2.4; luz.energy = 900
lo = bpy.data.objects.new('topo', luz); sc.collection.objects.link(lo); lo.location = (cx, cy, z0 + 4.5)

cam = bpy.data.cameras.new('cima'); cam.type = 'ORTHO'; cam.ortho_scale = lado
co = bpy.data.objects.new('cima', cam); sc.collection.objects.link(co)
co.location = (cx, cy, z0 + 10); co.rotation_euler = (0, 0, 0); sc.camera = co

sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 64; sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.render.resolution_x = sc.render.resolution_y = 512
sc.render.image_settings.file_format = 'PNG'; sc.render.image_settings.color_mode = 'RGBA'
sc.render.filepath = destino
bpy.ops.render.render(write_still=True)
print('sombra', destino, 'lado', round(lado, 3))
