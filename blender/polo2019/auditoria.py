# Renders de auditoria: vistas ortográficas (lateral, frontal, traseira, topo) e 3/4 com 85 mm.
import bpy, math, mathutils
from medidas import D

def camera(nome, loc, alvo, orto=None, lente=85):
    cam = bpy.data.objects.get(nome)
    if not cam:
        cam = bpy.data.objects.new(nome, bpy.data.cameras.new(nome))
        bpy.context.scene.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (mathutils.Vector(alvo) - mathutils.Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    if orto:
        cam.data.type = 'ORTHO'; cam.data.ortho_scale = orto
    else:
        cam.data.type = 'PERSP'; cam.data.lens = lente
    cam.data.clip_end = 200
    return cam

def vistas():
    """Câmeras padrão de auditoria. Retorna lista (nome, câmera, resolução)."""
    zc = D['altura'] / 2
    return [
        ('lateral',  camera('cam_lateral', (12, 0, zc), (0, 0, zc), orto=4.6), (1600, 700)),
        ('frontal',  camera('cam_frontal', (0, -12, zc), (0, 0, zc), orto=2.2), (800, 700)),
        ('traseira', camera('cam_traseira', (0, 7.0, zc), (0, 0, zc), orto=2.2), (800, 700)),
        ('topo',     camera('cam_topo', (0, 0, 12), (0, 0, 0), orto=4.6), (1600, 700)),
        ('tres_quartos', camera('cam_34', (6.9, -9.2, 0.80), (0.0, -0.05, 0.60), lente=85), (1920, 1200)),
    ]

def render(pasta, nomes=None, amostras=32, denoise=True):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'
    sc.cycles.samples = amostras; sc.cycles.use_denoising = denoise
    saidas = []
    for nome, cam, (w, h) in vistas():
        if nomes and nome not in nomes: continue
        if nome == 'topo': cam.rotation_euler = (0, 0, math.pi / 2)
        sc.camera = cam; sc.render.resolution_x = w; sc.render.resolution_y = h
        sc.render.filepath = f'{pasta}/{nome}.png'
        bpy.ops.render.render(write_still=True)
        saidas.append(sc.render.filepath)
    return saidas
