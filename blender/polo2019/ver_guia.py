# Render rápido: casca guia ajustada (cinza) x referência (vermelha, em arame) nas vistas ortográficas.
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, math
import casca
saida = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
MODO = os.environ.get('MODO', 'guia')
if MODO == 'guia':
    g = casca.criar_guia(); g.hide_render = False
with bpy.data.libraries.load('/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend') as (a, b): b.objects = list(a.objects)
mr = bpy.data.materials.new('r'); mr.diffuse_color = (1, 0.1, 0.1, 1); mr.use_nodes = True
mr.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (1, 0.05, 0.05, 1)
for ob in (b.objects if MODO == 'ref' else []):
    if ob.name.startswith(('int', 'interior', 'steering', 'misc2')): continue
    bpy.context.scene.collection.objects.link(ob); ob.data.materials.clear(); ob.data.materials.append(mr)
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 8; sc.cycles.device = 'CPU'
sc.render.resolution_x = 1000; sc.render.resolution_y = 500
w = bpy.data.worlds.new('w'); w.use_nodes = True; w.node_tree.nodes['Background'].inputs[1].default_value = 0.6; sc.world = w
sol = bpy.data.objects.new('sol', bpy.data.lights.new('sol', 'SUN')); sol.data.energy = 3; sol.rotation_euler = (0.7, 0.2, 2.2); sc.collection.objects.link(sol)
for nome, loc, rot, esc in (('lat', (8, 0, 0.7), (math.pi/2, 0, math.pi/2), 4.6), ('fre', (0, -8, 0.7), (math.pi/2, 0, 0), 2.3),
                            ('tra', (0, 8, 0.7), (math.pi/2, 0, math.pi), 2.3), ('topo', (0, 0, 8), (0, 0, math.pi/2), 4.6),
                            ('tq', (5.5, -6.5, 2.2), (math.radians(78), 0, math.radians(40)), 5.2)):
    c = bpy.data.objects.new(nome, bpy.data.cameras.new(nome)); c.data.type = 'ORTHO' if nome != 'tq' else 'PERSP'; c.data.ortho_scale = esc; c.data.lens = 50
    c.location = loc; c.rotation_euler = rot; sc.collection.objects.link(c); sc.camera = c
    sc.render.resolution_y = 500 if nome in ('lat', 'topo') else 800; sc.render.resolution_x = 1000 if nome in ('lat','topo') else 800
    if nome == 'tq': sc.render.resolution_x, sc.render.resolution_y = 1200, 700
    sc.render.filepath = os.path.join(saida, nome + '.png'); bpy.ops.render.render(write_still=True)
