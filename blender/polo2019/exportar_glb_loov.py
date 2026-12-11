# Exporta o carro final (carro_loov.blend, feito por carro_ref.py) como GLB leve para o app:
# mesma convenção do hatch.glb antigo — frente em +X, chão em z=0, centro na origem, Y pra cima no glTF.
# Uso: python exportar_glb_loov.py -- <carro_loov.blend> <saida.glb>
# Env: RAZAO (decimação da carroceria, padrão 0.35)
import sys, os, math
import bpy

args = sys.argv[sys.argv.index('--') + 1:]
origem, destino = args[0], args[1]
RAZAO = float(os.environ.get('RAZAO', '0.35'))

bpy.ops.wm.open_mainfile(filepath=origem)

# tira estúdio, luzes, câmeras e o interior (o vidro é opaco no mapa, não aparece)
FORA = ('infinity_cove', 'softbox', 'int1', 'int2', 'int3', 'interior')
for ob in list(bpy.data.objects):
    sem_carro = ob.type == 'MESH' and any(sl.material and sl.material.name.startswith(('ring_light', 'orig_ring_light')) for sl in ob.material_slots)
    if ob.type in ('LIGHT', 'CAMERA') or ob.name.startswith(FORA) or sem_carro:
        bpy.data.objects.remove(ob)

# adesivos (F1) não aparecem no mapa: saem
for ob in list(bpy.data.objects):
    if ob.type == 'MESH' and any(sl.material and sl.material.name.startswith('adesivo') for sl in ob.material_slots):
        bpy.data.objects.remove(ob)

# os materiais antigos saem do caminho, pra os novos ficarem com o nome exato ("pintura", não "pintura.001")
for m in list(bpy.data.materials):
    m.name = 'orig_' + m.name
# materiais simples (sem nós procedurais), mesma paleta do hatch.glb antigo
def mat(nome, cor, metal, rug):
    m = bpy.data.materials.new('web_' + nome); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*cor, 1.0)
    b.inputs['Metallic'].default_value = metal
    b.inputs['Roughness'].default_value = rug
    m.name = nome
    return m

W = {
    'pintura':   mat('pintura',   (0.342, 0.011, 0.014), 0.35, 0.32),
    'vidro':     mat('vidro',     (0.007, 0.009, 0.011), 0.0, 0.14),
    'plastico':  mat('plastico',  (0.011, 0.011, 0.012), 0.0, 0.6),
    'grade':     mat('grade',     (0.020, 0.020, 0.022), 0.2, 0.5),
    'farol':     mat('farol',     (0.624, 0.672, 0.716), 0.2, 0.05),
    'lanterna':  mat('lanterna',  (0.631, 0.005, 0.012), 0.0, 0.1),
    'lant_int':  mat('lant_int',  (0.180, 0.004, 0.008), 0.3, 0.2),
    'cromo':     mat('cromo',     (0.694, 0.694, 0.672), 0.5, 0.12),
    'led':       mat('led',       (0.922, 0.939, 1.0), 0.0, 0.2),
    'roda':      mat('roda',      (0.55, 0.56, 0.57), 0.5, 0.25),
    'grafite':   mat('grafite',   (0.042, 0.045, 0.05), 0.8, 0.3),
    'pneu':      mat('pneu',      (0.008, 0.008, 0.008), 0.0, 0.88),
    'branco':    mat('branco',    (0.80, 0.80, 0.78), 0.0, 0.3),     # 2ª cor fixa (F1 vermelho e branco)
}
# material antigo -> material web (pelo prefixo do nome)
# roda_pneu (Capella: roda e pneu na mesma textura) vem antes de 'roda'
MAPA = [('roda_pneu', 'pneu'), ('roda_grafite', 'grafite'), ('lente_fume', 'lanterna'),   # Vela (blender/cartas/vela.py)
        ('pintura', 'pintura'), ('vidro', 'vidro'), ('plastico', 'plastico'), ('grade', 'grade'),
        ('lente_vermelha', 'lanterna'), ('lanterna_interna', 'lant_int'), ('lanterna', 'lanterna'),
        ('lente', 'farol'), ('refletor', 'cromo'), ('led_vermelho', 'lanterna'), ('led', 'led'),
        ('cromo', 'cromo'), ('interno', 'plastico'), ('roda_escura', 'grafite'), ('roda', 'roda'),
        ('disco', 'grafite'), ('pinca', 'grafite'), ('pneu', 'pneu'), ('espelho', 'cromo'), ('drl', 'led'),
        ('junta', 'plastico'), ('farol', 'farol'), ('bloqueio', 'plastico'), ('ambar', 'farol'),
        # materiais do F1 (blender/cartas/f1_rigel.py)
        ('branco', 'branco'), ('carbono', 'plastico'), ('mecanica', 'grafite'), ('metal_escuro', 'grafite'),
        ('metal', 'cromo'), ('aro', 'grafite'),
        # materiais do F1 de 2020 (blender/cartas/f1_arcturus.py)
        ('carenagem', 'pintura'), ('asa', 'pintura'), ('numero', 'branco'), ('halo', 'grafite'), ('camera', 'plastico'),
        # materiais da picape Capella (blender/cartas/capella.py)
        ('carroceria', 'pintura')]
def web(m):
    if m is None: return W['plastico']
    nome = m.name[5:] if m.name.startswith('orig_') else m.name
    for pre, alvo in MAPA:
        if nome.startswith(pre): return W[alvo]
    print('material sem mapa:', m.name); return W['plastico']

# vidro misturado com carroceria no mesmo objeto: separa o vidro antes,
# senão a decimação da carroceria rasga o para-brisa
mistos = [ob for ob in bpy.data.objects if ob.type == 'MESH' and len(ob.material_slots) > 1
          and any(sl.material and 'vidro' in sl.material.name for sl in ob.material_slots)]
for ob in mistos:
    iv = {i for i, sl in enumerate(ob.material_slots) if sl.material and 'vidro' in sl.material.name}
    nv = sum(1 for f in ob.data.polygons if f.material_index in iv)
    if nv == 0 or nv == len(ob.data.polygons): continue
    if ob.data.users > 1: ob.data = ob.data.copy()
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='DESELECT')
    for i, sl in enumerate(ob.material_slots):
        if sl.material and 'vidro' in sl.material.name:
            ob.active_material_index = i; bpy.ops.object.material_slot_select()
    bpy.ops.mesh.separate(type='SELECTED'); bpy.ops.object.mode_set(mode='OBJECT')

for ob in bpy.data.objects:
    if ob.type != 'MESH': continue
    for s in ob.material_slots:
        if s.material not in W.values():
            s.material = web(s.material)
    # subdivisão leve nas rodas/pneus
    for md in ob.modifiers:
        if md.type == 'SUBSURF':
            md.levels = md.render_levels = 0
    # pneu: malha original muito densa pra 54 px de carro na tela
    if 'pneu' in ob.name:
        d = ob.modifiers.new('decima', 'DECIMATE'); d.ratio = 0.12
    # carroceria: decima (rodas e grade já são leves)
    # capô, tampa traseira e vidros (qualquer objeto com vidro) quebram com a decimação: ficam inteiros
    so_vidro = bool(ob.material_slots) and all(sl.material is W['vidro'] for sl in ob.material_slots)
    if not so_vidro and not ob.name.startswith(('roda', 'grade_loov', 'retrovisor', 'bonnet', 'boot', 'cam')) and len(ob.data.polygons) > 300:
        d = ob.modifiers.new('decima', 'DECIMATE'); d.ratio = RAZAO; d.use_collapse_triangulate = True
        # a normal ponderada precisa vir depois da decimação
        for md in list(ob.modifiers):
            if md.type == 'WEIGHTED_NORMAL':
                n = ob.modifiers.new('WN2', 'WEIGHTED_NORMAL'); n.keep_sharp = True
                ob.modifiers.remove(md)

# frente (-Y) -> +X, tudo sob uma raiz
raiz = bpy.data.objects.new('loov_hatch', None); bpy.context.scene.collection.objects.link(raiz)
raiz.rotation_euler = (0, 0, math.pi / 2)
for ob in bpy.data.objects:
    if ob is not raiz and ob.parent is None: ob.parent = raiz

bpy.ops.export_scene.gltf(filepath=destino, export_format='GLB', export_apply=True, export_yup=True,
                          export_texcoords=False, export_normals=True, export_cameras=False, export_lights=False)
dg = bpy.context.evaluated_depsgraph_get()
tris = sum(len(o.evaluated_get(dg).data.loop_triangles) for o in bpy.data.objects if o.type == 'MESH')
if os.environ.get('LISTA'):
    for o in sorted((o for o in bpy.data.objects if o.type == 'MESH'), key=lambda o: -len(o.evaluated_get(dg).data.loop_triangles))[:12]:
        print(' ', o.name, len(o.evaluated_get(dg).data.loop_triangles))
print('GLB', destino, os.path.getsize(destino) // 1024, 'KB', tris, 'triângulos')
