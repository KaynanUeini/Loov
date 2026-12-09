# Renders do carro colecionável: herói 3/4, carta (retrato), lateral e ícone de rota (de cima, fundo transparente).
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, math
from mathutils import Vector
saida = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.open_mainfile(filepath=os.path.join(os.path.abspath(saida), 'carro_loov.blend'))
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.use_denoising = True
AM = int(os.environ.get('AMOSTRAS', '48'))
def cam(nome, loc, alvo, lente=85, w=1600, h=1000, transp=False):
    c = bpy.data.objects.new(nome, bpy.data.cameras.new(nome)); sc.collection.objects.link(c)
    c.location = loc; c.data.lens = lente
    c.rotation_euler = (Vector(alvo) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = c; sc.render.resolution_x, sc.render.resolution_y = w, h; sc.render.film_transparent = transp
    sc.cycles.samples = AM; sc.render.filepath = os.path.join(saida, nome + '.png'); bpy.ops.render.render(write_still=True)
vistas = os.environ.get('VISTAS', 'heroi,carta,lateral,icone').split(',')
if 'heroi' in vistas: cam('heroi', (5.6, -8.4, 1.05), (0.1, -0.1, 0.62))
if 'traseira' in vistas: cam('traseira', (-4.6, 6.6, 1.45), (0, 0.2, 0.62), lente=60)
if 'carta' in vistas: cam('carta', (-7.4, -9.0, 1.55), (0.15, -0.15, 0.62), lente=60, w=1000, h=1400)
if 'lateral' in vistas: cam('lateral', (11.5, 0, 0.75), (0, 0, 0.68), lente=85, w=1600, h=700)
if 'icone' in vistas:
    for o in bpy.data.objects:
        if o.name.startswith(('infinity_cove',)): o.hide_render = True
    cam('icone', (3.2, -4.2, 6.0), (0, 0, 0.4), lente=50, w=900, h=900, transp=True)
