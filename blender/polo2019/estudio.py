# Estúdio fotográfico: Infinity Cove, ring light cilíndrica (invisível à câmera),
# softbox de topo e duas rim lights laterais. Câmera 85 mm em 3/4 dianteiro baixo.
import bpy, bmesh, math
import numpy as np
from mathutils import Vector

def cove():
    # perfil: chão longo que sobe em curva larga até a parede de fundo
    pts = [(y, 0.0) for y in np.linspace(-16, 5, 8)]
    R = 3.5
    for a in np.linspace(0, math.pi / 2, 14)[1:]:
        pts.append((5 + R * math.sin(a), R - R * math.cos(a)))
    pts += [(5 + R, z) for z in (5, 9, 14)]
    bm = bmesh.new()
    xs = np.linspace(-18, 18, 3)
    grid = [[bm.verts.new((x, y, z)) for (y, z) in pts] for x in xs]
    for i in range(len(xs) - 1):
        for j in range(len(pts) - 1):
            bm.faces.new((grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new('infinity_cove'); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    ob = bpy.data.objects.new('infinity_cove', me); bpy.context.scene.collection.objects.link(ob)
    if me.polygons[0].normal.z < 0:
        me.flip_normals()
    m = bpy.data.materials.new('cove'); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (0.055, 0.055, 0.06, 1); b.inputs['Roughness'].default_value = 0.42
    me.materials.append(m)
    ob.modifiers.new('Subdivision', 'SUBSURF').levels = 2
    return ob

def ring_light(raio=5.2, altura=2.6, z0=0.25, forca=5.0):
    """Cilindro aberto (sem tampas) com faixa de luz: Gradient -> Color Ramp -> Mix(Transparente, Emissão)."""
    bm = bmesh.new(); k = 96
    baixo = [bm.verts.new((raio * math.cos(a), raio * math.sin(a), z0)) for a in np.linspace(0, 2 * math.pi, k, endpoint=False)]
    cima = [bm.verts.new((v.co.x, v.co.y, z0 + altura)) for v in baixo]
    for i in range(k):
        bm.faces.new((baixo[i], baixo[(i + 1) % k], cima[(i + 1) % k], cima[i]))
    me = bpy.data.meshes.new('ring_light'); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new('ring_light', me); bpy.context.scene.collection.objects.link(ob)
    m = bpy.data.materials.new('ring_light'); m.use_nodes = True; nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    tc = nt.nodes.new('ShaderNodeTexCoord'); mp = nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Rotation'].default_value = (0, -math.pi / 2, 0)   # gradiente ao longo da altura (Z)
    gr = nt.nodes.new('ShaderNodeTexGradient'); gr.gradient_type = 'LINEAR'
    cr = nt.nodes.new('ShaderNodeValToRGB'); e = cr.color_ramp
    e.elements[0].position = 0.0; e.elements[0].color = (0, 0, 0, 1)
    e.elements[1].position = 1.0; e.elements[1].color = (0, 0, 0, 1)
    for pos in (0.35, 0.65):
        el = e.elements.new(pos); el.color = (1, 1, 1, 1)
    em = nt.nodes.new('ShaderNodeEmission'); em.inputs['Strength'].default_value = forca
    tr = nt.nodes.new('ShaderNodeBsdfTransparent')
    mx = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(tc.outputs['Generated'], mp.inputs['Vector']); nt.links.new(mp.outputs['Vector'], gr.inputs['Vector'])
    nt.links.new(gr.outputs['Fac'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], mx.inputs['Fac'])
    nt.links.new(tr.outputs[0], mx.inputs[1]); nt.links.new(em.outputs[0], mx.inputs[2])
    nt.links.new(mx.outputs[0], out.inputs['Surface'])
    me.materials.append(m)
    ob.visible_camera = False
    return ob

def softbox(nome, loc, tam, forca, alvo=(0, 0, 0)):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc)
    ob = bpy.context.active_object; ob.name = nome
    from mathutils import Matrix
    ob.data.transform(Matrix.Diagonal((tam[0], tam[1], 1, 1)))
    ob.rotation_euler = (Vector(alvo) - Vector(loc)).to_track_quat('Z', 'Y').to_euler()
    m = bpy.data.materials.new(nome); m.use_nodes = True; nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    em = nt.nodes.new('ShaderNodeEmission'); em.inputs['Strength'].default_value = forca
    out = nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(em.outputs[0], out.inputs['Surface'])
    ob.data.materials.append(m); ob.visible_camera = False
    return ob

def area(nome, loc, alvo, w, h, potencia):
    l = bpy.data.lights.new(nome, 'AREA'); l.shape = 'RECTANGLE'; l.size = w; l.size_y = h; l.energy = potencia
    ob = bpy.data.objects.new(nome, l); bpy.context.scene.collection.objects.link(ob)
    ob.location = loc; ob.rotation_euler = (Vector(alvo) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    return ob

def construir():
    sc = bpy.context.scene
    w = bpy.data.worlds.new('estudio'); sc.world = w; w.use_nodes = True
    w.node_tree.nodes['Background'].inputs[0].default_value = (0.004, 0.004, 0.005, 1)
    cove(); ring_light()
    softbox('softbox_topo', (0, 0, 4.2), (2.6, 5.0), 9.0, alvo=(0, 0, 0))
    area('rim_esq', (-4.2, 3.2, 1.3), (0, 0.6, 0.5), 2.5, 1.2, 650)
    area('rim_dir', (4.2, 3.2, 1.3), (0, 0.6, 0.5), 2.5, 1.2, 650)
    area('preenchimento', (4.5, -5.5, 2.2), (0, -0.4, 0.6), 3.0, 2.0, 250)
    sc.render.engine = 'CYCLES'; sc.cycles.device = 'GPU' if False else 'CPU'
    sc.cycles.use_denoising = True
    sc.view_settings.view_transform = 'AgX'; sc.view_settings.look = 'AgX - Medium High Contrast'; sc.view_settings.exposure = -0.35
    sc.cycles.max_bounces = 10; sc.cycles.transmission_bounces = 10; sc.cycles.glossy_bounces = 6
