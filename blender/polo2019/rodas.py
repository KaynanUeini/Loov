# Rodas e pneus por simetria radial: perfil girado (Spin 360°) para pneu e aro,
# 1 fatia de raio + Array em volta do eixo + Weld para os raios; disco e pinça atrás.
import bpy, bmesh, math
import numpy as np
from mathutils import Matrix, Vector
from medidas import D

R_PNEU = D['pneu_raio']; L_PNEU = D['pneu_largura']; R_ARO = D['aro_pol'] * 0.0254 / 2

def girar(nome, perfil, mat, passos=96, fechado=False):
    """perfil: lista de (a, r) com a = posição no eixo (X), r = raio. Gira 360° em volta de X."""
    bm = bmesh.new()
    vs = [bm.verts.new((a, 0, r)) for a, r in perfil]
    es = [bm.edges.new((vs[i], vs[i + 1])) for i in range(len(vs) - 1)]
    if fechado: es.append(bm.edges.new((vs[-1], vs[0])))
    bmesh.ops.spin(bm, geom=vs + es, angle=2 * math.pi, steps=passos, axis=(1, 0, 0), cent=(0, 0, 0))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat)
    for p in me.polygons: p.use_smooth = True
    return ob

def perfil_pneu():
    """Meio perfil do pneu (a >= 0), com ombro chanfrado, flanco abaulado e sulcos."""
    w = L_PNEU / 2; R = R_PNEU; ra = R_ARO + 0.004
    lado = [(w * 0.80, ra), (w * 0.93, ra + 0.012), (w * 1.02, ra + 0.040), (w * 1.05, ra + 0.065),   # flanco abaulado
            (w * 1.03, R - 0.030), (w * 0.97, R - 0.012), (w * 0.88, R - 0.002)]                         # ombro chanfrado
    banda = []
    for a in (0.80, 0.58, 0.34, 0.10):   # sulcos longitudinais
        banda += [(w * a, R), (w * a - 0.003, R), (w * a - 0.004, R - 0.008), (w * a - 0.011, R - 0.008), (w * a - 0.012, R)]
    meio = lado + banda + [(0.0, R)]
    return meio + [(-a, r) for a, r in meio[::-1][1:]]

def roda(nome, M):
    objs = []
    pneu = girar(nome + '_pneu', perfil_pneu()[::-1], M['pneu'], passos=128)
    pneu.modifiers.new('Subdivision', 'SUBSURF').levels = 1
    objs.append(pneu)
    # aro: tala, flange e borda externa
    w = L_PNEU / 2
    aro_perfil = [(-w * 0.85, R_ARO - 0.012), (-w * 0.90, R_ARO + 0.010), (-w * 0.78, R_ARO + 0.006), (-w * 0.70, R_ARO - 0.012),
                  (-w * 0.2, R_ARO - 0.030), (w * 0.35, R_ARO - 0.030), (w * 0.65, R_ARO - 0.014), (w * 0.78, R_ARO + 0.004),
                  (w * 0.90, R_ARO + 0.012), (w * 0.95, R_ARO + 0.002), (w * 0.88, R_ARO - 0.016)]
    aro = girar(nome + '_aro', aro_perfil, M['roda'], passos=96)
    objs.append(aro)
    # 1 fatia (raio em Y) + Array em volta do eixo + Weld; côncavo (dish): cubo recuado, borda para fora
    bm = bmesh.new(); secs = []
    for t in np.linspace(0, 1, 9):
        r = 0.058 + t * (R_ARO - 0.03 - 0.058)
        a = w * 0.30 + w * 0.48 * (t ** 1.6)          # concavidade: sobe para fora perto do aro
        larg = 0.040 - 0.012 * t + 0.010 * max(0, t - 0.75) * 4
        esp = 0.020 - 0.006 * t
        ang = math.radians(6) * 0
        sec = [(a + esp * 0.5, -larg / 2 * 0.75, r), (a + esp * 0.5, larg / 2 * 0.75, r), (a, larg / 2, r), (a - esp * 0.5, larg / 2 * 0.8, r),
               (a - esp * 0.5, -larg / 2 * 0.8, r), (a, -larg / 2, r)]
        secs.append([bm.verts.new(p) for p in sec])
    for s0, s1 in zip(secs[:-1], secs[1:]):
        for j in range(6): bm.faces.new((s0[j], s0[(j + 1) % 6], s1[(j + 1) % 6], s1[j]))
    bm.faces.new(secs[0][::-1])
    me = bpy.data.meshes.new(nome + '_raio'); bm.to_mesh(me); bm.free()
    raio = bpy.data.objects.new(nome + '_raios', me); bpy.context.scene.collection.objects.link(raio)
    me.materials.append(M['roda'])
    for p in me.polygons: p.use_smooth = True
    piv = bpy.data.objects.new(nome + '_pivo_raios', None); bpy.context.scene.collection.objects.link(piv)
    piv.rotation_euler = (2 * math.pi / 10, 0, 0)
    # raio duplo: duas fatias defasadas formam o "V"; 10 cópias no total
    ar = raio.modifiers.new('Array', 'ARRAY'); ar.use_relative_offset = False; ar.use_object_offset = True
    ar.offset_object = piv; ar.count = 10; ar.use_merge_vertices = True; ar.merge_threshold = 0.0005
    raio.modifiers.new('Weld', 'WELD').merge_threshold = 0.0005
    raio.modifiers.new('Subdivision', 'SUBSURF').levels = 2
    objs += [raio, piv]
    # cubo central (girado) e calota
    cubo = girar(nome + '_cubo', [(w * 0.18, 0.0), (w * 0.30, 0.030), (w * 0.33, 0.062), (w * 0.28, 0.066), (w * 0.10, 0.068)], M['roda'], passos=48)
    calota = girar(nome + '_calota', [(w * 0.36, 0.0), (w * 0.355, 0.022), (w * 0.33, 0.028)], M['roda_escura'], passos=48)
    objs += [cubo, calota]
    # disco de freio e pinça
    disco = girar(nome + '_disco', [(-0.02, 0.07), (-0.02, 0.135), (0.002, 0.135), (0.002, 0.07)], M['disco'], passos=72, fechado=True)
    objs.append(disco)
    bm = bmesh.new(); secs = []
    for ang in np.radians(np.linspace(55, 115, 7)):
        sec = [(-0.04, 0.115, 0), (0.025, 0.115, 0), (0.025, 0.165, 0), (-0.04, 0.165, 0)]
        secs.append([bm.verts.new((a, math.cos(ang) * r, math.sin(ang) * r)) for a, r, _ in sec])
    for s0, s1 in zip(secs[:-1], secs[1:]):
        for j in range(4): bm.faces.new((s0[j], s0[(j + 1) % 4], s1[(j + 1) % 4], s1[j]))
    bm.faces.new(secs[0][::-1]); bm.faces.new(secs[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(nome + '_pinca'); bm.to_mesh(me); bm.free()
    pinca = bpy.data.objects.new(nome + '_pinca', me); bpy.context.scene.collection.objects.link(pinca); me.materials.append(M['pinca'])
    b = pinca.modifiers.new('Bevel', 'BEVEL'); b.width = 0.006; b.segments = 2
    objs.append(pinca)
    return objs

def construir(M):
    col = bpy.data.collections.new('Rodas'); bpy.context.scene.collection.children.link(col)
    for nome, y, x in (('roda_de', D['y_eixo_d'], D['bitola_dianteira'] / 2), ('roda_dd', D['y_eixo_d'], -D['bitola_dianteira'] / 2),
                       ('roda_te', D['y_eixo_t'], D['bitola_traseira'] / 2), ('roda_td', D['y_eixo_t'], -D['bitola_traseira'] / 2)):
        raiz = bpy.data.objects.new(nome, None); col.objects.link(raiz)
        raiz.location = (x, y, D['z_eixo'])
        if x < 0: raiz.rotation_euler = (0, 0, math.pi)
        for o in roda(nome, M):
            for c in o.users_collection: c.objects.unlink(o)
            col.objects.link(o)
            if o.parent is None: o.parent = raiz
