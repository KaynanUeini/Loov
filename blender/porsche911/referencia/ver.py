# Vistas rápidas (Workbench) com cor por material, para planejar as mudanças
import bpy, sys, math, os
from mathutils import Vector
arq = sys.argv[sys.argv.index('--') + 1]; saida = sys.argv[sys.argv.index('--') + 2]
bpy.ops.wm.open_mainfile(filepath=arq)
COR = {'body color 911 991': (.75,.75,.72), 'glass window': (.1,.15,.2), 'chrome': (.9,.9,.95), 'plastic black': (.08,.08,.08),
       'porsche logo': (1,.8,0), 'light red': (.9,.1,.1), 'light red led': (1,.2,.2), 'metal red': (.6,.05,.05), 'glass lamp': (.6,.8,1),
       'rims': (.5,.5,.55), 'rubber & tires': (.05,.05,.05), 'internal': (.3,.2,.1), 'light': (1,1,.6), 'metal 1': (.4,.4,.45)}
for m in bpy.data.materials:
    m.use_nodes = True; b = m.node_tree.nodes.get('Principled BSDF')
    if b is None: b = m.node_tree.nodes.new('ShaderNodeBsdfPrincipled'); m.node_tree.links.new(b.outputs[0], m.node_tree.nodes['Material Output'].inputs[0])
    b.inputs['Base Color'].default_value = (*COR.get(m.name, (1, 0, 1)), 1); b.inputs['Roughness'].default_value = .4
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 8; sc.cycles.use_denoising = True
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[1].default_value = 1.2
sc.render.resolution_x, sc.render.resolution_y = 1200, 700
def cam(n, loc, alvo, orto=None):
    c = bpy.data.objects.new(n, bpy.data.cameras.new(n)); sc.collection.objects.link(c); c.location = loc
    if orto: c.data.type = 'ORTHO'; c.data.ortho_scale = orto
    else: c.data.lens = 50
    c.rotation_euler = (Vector(alvo) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.camera = c
    sc.render.filepath = os.path.join(saida, n + '.png'); bpy.ops.render.render(write_still=True)
os.makedirs(saida, exist_ok=True)
cam('v34', (-4.2, -5.2, 1.3), (0, -0.2, 0.55))
cam('vtras34', (4.2, 5.2, 1.4), (0, 0.2, 0.55))
cam('vlado', (8, 0, 0.6), (0, 0, 0.6), 5)
cam('vfrente', (0, -8, 0.6), (0, 0, 0.6), 2.6)
cam('vtras', (0, 8, 0.6), (0, 0, 0.6), 2.6)
