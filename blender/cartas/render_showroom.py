# Giro 360° para o Showroom das Cartas: o carro gira numa mesa (turntable)
# dentro do estúdio (infinity cove + luzes fixas), a câmera fica parada.
# Uso: CORES=vermelho,branco PASSO=5 AMOSTRAS=24 blender -b -P render_showroom.py -- <pasta com carro_loov.blend>
# Saída: <pasta>/showroom/<cor>_<ângulo 000..355>.png
import sys, os, math, bpy
from mathutils import Vector

saida = os.path.abspath(sys.argv[sys.argv.index('--') + 1])
bpy.ops.wm.open_mainfile(filepath=os.path.join(saida, 'carro_loov.blend'))
sc = bpy.context.scene
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.use_denoising = True
sc.cycles.samples = int(os.environ.get('AMOSTRAS', '24'))
sc.render.film_transparent = False
W, H = [int(x) for x in os.environ.get('TAMANHO', '1280x720').split('x')]
sc.render.resolution_x, sc.render.resolution_y = W, H

# mesmas pinturas das cartas (render_pop_gen.py)
CORES = {'cinza': (0.10, 0.105, 0.11), 'amarelo': (0.80, 0.50, 0.0), 'prata': (0.50, 0.51, 0.53),
         'vermelho': (0.38, 0.012, 0.018), 'azul': (0.010, 0.06, 0.30), 'branco': (0.80, 0.80, 0.78),
         'preto': (0.012, 0.012, 0.014), 'laranja': (0.62, 0.11, 0.008), 'creme': (0.68, 0.58, 0.40), 'safira': (0.006, 0.025, 0.15), 'celeste': (0.042, 0.262, 0.341), 'verde': (0.028, 0.110, 0.042)}

# peças do carro = tudo que não é estúdio (cove, ring light, softbox, luzes, câmeras) e não tem pai
estudio = lambda o: o.name.startswith(('infinity_cove', 'ring_light', 'softbox')) or o.type in ('LIGHT', 'CAMERA')
raizes = [o for o in bpy.data.objects if not estudio(o) and o.parent is None]
# centro do carro (caixa das malhas) = eixo da mesa
pts = [o.matrix_world @ Vector(c) for o in bpy.data.objects if o.type == 'MESH' and not estudio(o) for c in o.bound_box]
cx = (min(p.x for p in pts) + max(p.x for p in pts)) / 2
cy = (min(p.y for p in pts) + max(p.y for p in pts)) / 2
comp = max(max(p.y for p in pts) - min(p.y for p in pts), max(p.x for p in pts) - min(p.x for p in pts))
mesa = bpy.data.objects.new('mesa', None); sc.collection.objects.link(mesa); mesa.location = (cx, cy, 0)
bpy.context.view_layer.update()
for o in raizes:
    mw = o.matrix_world.copy(); o.parent = mesa; o.matrix_world = mw

# câmera fixa: 3/4 dianteiro esquerdo, um pouco acima, enquadrando o carro em qualquer ângulo
dist = comp * float(os.environ.get('DIST', '2.25'))
dirc = Vector((-7.2, -9.0, 0)).normalized()
loc = Vector((cx, cy, 0)) + dirc * dist; loc.z = float(os.environ.get('ALTURA', '0.95'))
alvo = Vector((cx, cy, 0.50))
c = bpy.data.objects.new('showroom', bpy.data.cameras.new('showroom')); sc.collection.objects.link(c)
c.location = loc; c.data.lens = float(os.environ.get('LENTE', '70'))
c.rotation_euler = (alvo - loc).to_track_quat('-Z', 'Y').to_euler(); sc.camera = c

passo = int(os.environ.get('PASSO', '5'))
os.makedirs(os.path.join(saida, 'showroom'), exist_ok=True)
for nome in os.environ.get('CORES', 'vermelho').split(','):
    bpy.data.materials['pintura'].node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*CORES[nome], 1)
    for g in range(0, 360, passo):
        arq = os.path.join(saida, 'showroom', f'{nome}_{g:03d}.png')
        if os.path.exists(arq) and not os.environ.get('REFAZ'): continue   # retoma de onde parou
        mesa.rotation_euler = (0, 0, math.radians(g))
        sc.render.filepath = arq; bpy.ops.render.render(write_still=True)
