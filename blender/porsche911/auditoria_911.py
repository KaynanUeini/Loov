# Renders de auditoria do 911 (3/4 dianteiro 85 mm, 3/4 traseiro, lateral, frente e traseira ortográficas)
import sys, os, math, bpy
from mathutils import Vector
saida = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.open_mainfile(filepath=os.path.join(os.path.abspath(saida), 'carro_loov.blend'))
sc = bpy.context.scene; sc.cycles.samples = int(os.environ.get('AMOSTRAS', '16'))
VISTAS = os.environ.get('VISTAS', 'tres_quartos,traseira34,lateral,frontal,traseira').split(',')
def cam(n, loc, alvo, lente=85, orto=None, w=1400, h=800):
    c = bpy.data.objects.new(n, bpy.data.cameras.new(n)); sc.collection.objects.link(c); c.location = loc
    if orto: c.data.type = 'ORTHO'; c.data.ortho_scale = orto
    else: c.data.lens = lente
    c.rotation_euler = (Vector(alvo) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.camera = c
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.filepath = os.path.join(saida, n + '.png'); bpy.ops.render.render(write_still=True)
V = {'tres_quartos': lambda: cam('tres_quartos', (-7.2, -9.0, 0.75), (0.05, -0.2, 0.5)),
     'traseira34': lambda: cam('traseira34', (6.8, 9.4, 1.4), (0, 0.3, 0.5)),
     'lateral': lambda: cam('lateral', (12, 0, 0.6), (0, 0, 0.6), orto=5.2),
     'frontal': lambda: cam('frontal', (0, -12, 0.62), (0, 0, 0.62), orto=2.3, w=1000, h=800),
     'traseira': lambda: cam('traseira', (0, 12, 0.62), (0, 0, 0.62), orto=2.3, w=1000, h=800)}
for v in VISTAS:
    # vistas de trás: a parede do estúdio fica entre a câmera e o carro
    for o in bpy.data.objects:
        if o.name.startswith('infinity_cove'): o.hide_render = v.startswith('traseira')
    V[v]()
