# Renders para a carta (carro saindo da moldura, fundo transparente) e ícone de mapa visto de cima.
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, math
from mathutils import Vector
saida = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.open_mainfile(filepath=os.path.join(os.path.abspath(saida), 'carro_loov.blend'))
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.use_denoising = True
sc.cycles.samples = int(os.environ.get('AMOSTRAS', '40')); sc.render.film_transparent = True
for o in bpy.data.objects:
    if o.name.startswith('infinity_cove'): o.hide_render = True
CORES = {'cinza': (0.10, 0.105, 0.11), 'amarelo': (0.80, 0.50, 0.0), 'prata': (0.50, 0.51, 0.53), 'vermelho': (0.38, 0.012, 0.018), 'azul': (0.010, 0.06, 0.30), 'branco': (0.80, 0.80, 0.78), 'preto': (0.012, 0.012, 0.014), 'laranja': (0.62, 0.11, 0.008), 'creme': (0.68, 0.58, 0.40), 'safira': (0.006, 0.025, 0.15), 'celeste': (0.042, 0.262, 0.341), 'verde': (0.028, 0.110, 0.042)}
def cor(nome):
    bpy.data.materials['pintura'].node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*CORES[nome], 1)
def cam(nome, loc, alvo, lente, w, h, rot=None, orto=None):
    c = bpy.data.objects.new(nome, bpy.data.cameras.new(nome)); sc.collection.objects.link(c)
    c.location = loc; c.data.lens = lente
    if orto: c.data.type = 'ORTHO'; c.data.ortho_scale = orto
    c.rotation_euler = rot if rot else (Vector(alvo) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = c; sc.render.resolution_x, sc.render.resolution_y = w, h
    return c
for nome in ([] if os.environ.get('SEM_POP') else os.environ.get('CORES', 'vermelho').split(',')):
    cor(nome)
    cam('pop', (-3.0, -3.5, 0.36), (0.05, -0.30, 0.60), 24, 1500, 1500)
    sc.render.filepath = os.path.join(saida, f'pop_{nome}.png'); bpy.ops.render.render(write_still=True)
# GIROS: ângulos (graus) da câmera em volta do carro, pra a carta trocar a imagem conforme inclina
if os.environ.get('GIROS'):
    lx, ly, lz = (-3.0, -3.5, 0.36); r = math.hypot(lx, ly); a0 = math.atan2(ly, lx)
    for nome in os.environ.get('CORES', 'vermelho').split(','):
        cor(nome)
        for g in [int(x) for x in os.environ['GIROS'].split(',')]:
            a = a0 + math.radians(g)
            cam('giro', (r * math.cos(a), r * math.sin(a), lz), (0.05, -0.30, 0.60), 24, 1000, 1000)
            sc.render.filepath = os.path.join(saida, 'giro', f'{nome}_{g:+03d}.png'); bpy.ops.render.render(write_still=True)
if os.environ.get('MAPA'):
    cor('vermelho')
    cam('mapa', (0, 0, 10), None, 50, 700, 400, rot=(0, 0, -math.pi / 2), orto=4.4)
    sc.render.filepath = os.path.join(saida, 'mapa.png'); bpy.ops.render.render(write_still=True)
