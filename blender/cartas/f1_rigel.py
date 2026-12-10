# F1 das Cartas ("Rigel"), montado sobre o .skp que o Kaynan mandou (McLaren_MP4-4.skp).
# O que muda em relação ao arquivo original:
#  - pintura própria vermelha e branca: corte diagonal reto que sobe do bico até a
#    traseira (nada da pintura/adesivos originais);
#  - asa traseira nova (o arquivo só tinha os suportes): plano principal + flap e placas;
#  - todos os adesivos originais saem; entram patrocinadores INVENTADOS
#    (f1_adesivos.py: VOLTRA, NORDA, KESTREL, LOOV) e o número 12 no bico;
#  - rodas de F1 próprias: aro de 13" com prato fundo, 6 raios e porca de trava central,
#    pneu com o flanco alto e letras de uma marca inventada (ORBITA);
#  - emblema de petrolífera inventada (KESTREL, amarelo e vermelho) na lateral do sidepod,
#    no mesmo lugar do adesivo de petróleo do blueprint;
#  - materiais das Cartas (carbono, mecânica, pneu, roda), malha suavizada.
# Entrada: referencia.blend gerado do .skp (malha_skp.py, COMPRIMENTO=4.39).
# Uso: blender -b -P f1_rigel.py -- <pasta de saída>   → <saída>/carro_loov.blend (com o estúdio)
import sys, os, math
sys.path.insert(0, '/home/user/Loov/blender/polo2019')
import bpy, bmesh
import numpy as np
from mathutils import Vector
import materiais, estudio

REF = os.environ.get('REF', '/tmp/claude-0/s/106387107296/scratchpad/refmp4/referencia.blend')
ADESIVOS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'f1_adesivos')

# peças da carenagem (levam a pintura) e os materiais do .skp que eram pintura/adesivo
CARENAGEM = ('Engine Cover', 'Nose Cone', 'Hoop', 'Tub')
PINTADOS = {'_9', '_7', '_10', '_11', '_12', '_13', '_14', '_17', '_25', '_32', '_20', '_28',
            '_29', '_30', '_31', '_24', '_21', '_19', '_33', '[Color M00]', '[Color A05]'}
# demais materiais do .skp → materiais das Cartas
MAPA = {
    '[Color M07]': 'carbono', '[Color M08]': 'carbono', '[Color_009]1': 'carbono', '[Color_007]1': 'carbono',
    '[Color_007]3': 'carbono', '[Color_008]1': 'carbono', '[Color M09]': 'carbono', 'black': 'carbono', '_60': 'carbono',
    '[Color_007]2': 'mecanica', '[Chris_Hair]': 'mecanica', '[Color C07]': 'mecanica', 'Color_006': 'mecanica',
    '_37': 'mecanica', '_22': 'mecanica', '_26': 'mecanica', '_27': 'mecanica', '_18': 'mecanica', '_8': 'mecanica',
    '[Metal Corrugated Shiny]': 'metal', '[Metal Corrugated Shiny]1': 'mecanica',
    '[Metal Corrugated Shiny]2': 'metal_escuro', '[Metal Corrugated Shiny]3': 'mecanica', '_15': 'metal_escuro',
    '[Color M02]': 'metal_escuro',
    '[Black Lines 2]': 'grade', '[Black Lines 5]': 'grade', '[Black Perforated 3]': 'grade', '[Black Perforated 4]': 'grade',
    '[Black Dots 4]': 'grade', '_16': 'grade', '[Cladding Siding Tan]': 'grade', '[Fencing Construction]': 'grade',
    '[Translucent Glass Gray]': 'lente', '[Color H01]': 'interno',
}
# rodas: centro (y, z) e raio de cada eixo (o pneu é o que fica longe do cubo)
RODAS = {'F1 fw': (-1.255, 0.305, 0.305), 'rw#1': (1.655, 0.325, 0.325)}
ARO = 0.58                     # raio do aro / raio do pneu (13" num pneu de F1 dos anos 80)
# largura do pneu (|x| de dentro e de fora) de cada eixo
LARGURA = {'F1 fw': (0.767, 1.082), 'rw#1': (0.594, 1.083)}

# corte da pintura: plano que sobe do bico (y = -2,2; z = 0,10) até a traseira (y = +1,9; z = 0,62)
INCL = (0.62 - 0.10) / 4.1
N_CORTE = Vector((0, -INCL, 1)).normalized()
P_CORTE = Vector((0, -2.2, 0.10))

def dist_corte(c): return (Vector(c) - P_CORTE).dot(N_CORTE)

def materiais_f1():
    M = materiais.criar()
    p = materiais.principled
    # vermelho = mesmo valor da pintura "vermelho" das Cartas (o site não muda a cor dele);
    # sai a "pintura" padrão pra esta ficar com o nome exato (os renders procuram "pintura")
    bpy.data.materials.remove(M['pintura'])
    M['pintura'] = p('pintura', (0.38, 0.012, 0.018), 0.22, metal=0.25, coat=1.0, coat_rough=0.03)
    M['branco'] = p('branco', (0.80, 0.80, 0.78), 0.25, metal=0.0, coat=1.0, coat_rough=0.03)
    M['carbono'] = p('carbono', (0.014, 0.014, 0.016), 0.35, coat=0.5, coat_rough=0.08)
    M['mecanica'] = p('mecanica', (0.05, 0.05, 0.055), 0.45, metal=0.6)
    M['metal'] = p('metal', (0.62, 0.62, 0.64), 0.3, metal=1.0)
    M['metal_escuro'] = p('metal_escuro', (0.18, 0.18, 0.19), 0.35, metal=1.0)
    M['aro'] = p('aro', (0.20, 0.20, 0.21), 0.32, metal=1.0)          # magnésio grafite das rodas
    M['grade'] = p('grade', (0.012, 0.012, 0.013), 0.6)
    M['interno'] = p('interno', (0.03, 0.03, 0.032), 0.6)
    return M

def categoria(raiz, nome_mat, c):
    if raiz in RODAS:
        yc, zc, r = RODAS[raiz]
        # o aro original sai (fica só o pneu); o aro novo é feito em rodas_f1()
        return 'pneu' if math.hypot(c[1] - yc, c[2] - zc) > ARO * r else 'apagar'
    if raiz == 'Engine + GB' and c[1] > 1.75 and c[2] > 0.5: return 'pintura'      # asa traseira
    if nome_mat in PINTADOS and (raiz in CARENAGEM or nome_mat in ('[Color A05]',)): return 'livre'
    if nome_mat in PINTADOS: return 'mecanica'
    return MAPA.get(nome_mat, 'mecanica')

def cor_da_pintura(c):
    return 'pintura' if dist_corte(c) > 0 else 'branco'

def montar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(REF) as (a, b): b.objects = list(a.objects)
    M = materiais_f1()
    ORDEM = ['pintura', 'branco', 'carbono', 'mecanica', 'metal', 'metal_escuro', 'grade',
             'lente', 'interno', 'pneu', 'roda_escura']
    for ob in b.objects:
        if ob is None or ob.type != 'MESH': continue
        bpy.context.scene.collection.objects.link(ob)
        me = ob.data; raiz = ob.name.split('/')[0].split('.')[0]
        nomes = [m.name for m in me.materials] if me.materials else []
        bm = bmesh.new(); bm.from_mesh(me)
        # a pintura nova: corta as faces da carenagem no plano do corte (borda reta e limpa)
        def pintaveis():
            return [f for f in bm.faces if nomes and categoria(raiz, nomes[f.material_index], f.calc_center_median()) == 'livre']
        livres = pintaveis()
        if livres:
            geom = list({e for f in livres for e in f.edges} | set(livres) | {v for f in livres for v in f.verts})
            bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=P_CORTE, plane_no=N_CORTE)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if nomes and
                                   categoria(raiz, nomes[f.material_index], f.calc_center_median()) == 'apagar'], context='FACES')
        cats = []
        for f in bm.faces:
            c = f.calc_center_median()
            k = categoria(raiz, nomes[f.material_index] if nomes else '-', c)
            cats.append(cor_da_pintura(c) if k == 'livre' else k)
        bm.to_mesh(me); bm.free()
        me.materials.clear()
        for k in ORDEM: me.materials.append(M[k])
        me.polygons.foreach_set('material_index', [ORDEM.index(k) for k in cats])
        for p in me.polygons: p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(35))
        ob.modifiers.new('WN', 'WEIGHTED_NORMAL').keep_sharp = True
    asa_traseira(M)
    rodas_f1(M)
    return M

# ── rodas de F1 ───────────────────────────────────────────────────────────────────────
def revolver(nome, perfil, s, yc, zc, mat, n=64):
    # gira um perfil (x pra fora, raio) em volta do eixo da roda (paralelo a x)
    bm = bmesh.new(); anel = []
    for x, r in perfil:
        anel.append([bm.verts.new((s * x, yc + r * math.cos(2 * math.pi * k / n), zc + r * math.sin(2 * math.pi * k / n)))
                     for k in range(n)])
    for a, b in zip(anel, anel[1:]):
        for k in range(n):
            q = (a[k], a[(k + 1) % n], b[(k + 1) % n], b[k])
            if len(set(q)) == 4: bm.faces.new(q)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free(); me.materials.append(mat)
    for p in me.polygons: p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(50))
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    return ob

def raio_aro(nome, s, yc, zc, ang, x0, r0, x1, r1, larg, esp, mat):
    # um raio do aro: barra que sai do cubo e segue o prato até a borda
    d = Vector((0, math.cos(ang), math.sin(ang))); t = Vector((0, -math.sin(ang), math.cos(ang)))
    bm = bmesh.new(); vs = []
    for x, r, w in ((x0, r0, larg * 1.25), (x1, r1, larg * 0.8)):
        for dx in (0, esp):
            for dw in (-w / 2, w / 2):
                p = Vector((s * (x + dx), yc, zc)) + d * r + t * dw
                vs.append(bm.verts.new(p))
    F = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    for f in F: bm.faces.new([vs[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free(); me.materials.append(mat)
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)

def rodas_f1(M):
    for raiz, (yc, zc, R) in RODAS.items():
        xi, xo = LARGURA[raiz]; rr = ARO * R
        for s in (-1, 1):
            n = f'aro_{raiz.split()[0].replace("#", "")}_{"dir" if s > 0 else "esq"}'
            # tambor do aro (de dentro até a borda de fora) e o fundo fechado
            revolver(n + '_tambor', [(xi + 0.02, 0.0), (xi + 0.02, rr - 0.004), (xo - 0.012, rr - 0.004)], s, yc, zc, M['roda_escura'])
            # borda polida
            revolver(n + '_borda', [(xo - 0.012, rr - 0.004), (xo - 0.003, rr + 0.003), (xo + 0.001, rr - 0.006),
                                    (xo - 0.004, rr - 0.016)], s, yc, zc, M['metal'])
            # prato fundo (côncavo) até o cubo
            revolver(n + '_prato', [(xo - 0.004, rr - 0.016), (xo - 0.03, rr * 0.55), (xo - 0.046, 0.06),
                                    (xo - 0.046, 0.05), (xo - 0.022, 0.048), (xo - 0.022, 0.0)], s, yc, zc, M['aro'])
            # porca de trava central (sextavada) com a ponta mais estreita
            revolver(n + '_porca', [(xo - 0.022, 0.044), (xo + 0.016, 0.044), (xo + 0.024, 0.03), (xo + 0.024, 0.0)],
                     s, yc, zc, M['metal'], n=6)
            # 8 raios sobre o prato
            for k in range(8):
                raio_aro(f'{n}_raio{k}', s, yc, zc, 2 * math.pi * k / 8 + 0.3,
                         xo - 0.047, 0.05, xo - 0.012, rr - 0.02, 0.022, 0.012, M['metal'])

# ── asa traseira (o .skp só tem os dois suportes no meio) ────────────────────────────
ASA = dict(meia=0.50, y0=1.86, corda=0.25, z0=0.745, ang=11.0,         # plano principal
           flap_y0=2.06, flap_corda=0.12, flap_z0=0.805, flap_ang=34.0)

def perfil(c, ang, y0, z0, esp=0.11, n=18):
    # perfil de asa (espessura NACA de 4 dígitos) inclinado com a borda de fuga pra cima
    t = (1 - np.cos(np.linspace(0, np.pi, n))) / 2
    e = 5 * esp * (0.2969 * np.sqrt(t) - 0.126 * t - 0.3516 * t ** 2 + 0.2843 * t ** 3 - 0.1036 * t ** 4)
    a = math.radians(ang); d = np.array([math.cos(a), math.sin(a)]); nn = np.array([-math.sin(a), math.cos(a)])
    cima = [np.array([y0, z0]) + d * c * ti + nn * c * ei for ti, ei in zip(t, e)]
    baixo = [np.array([y0, z0]) + d * c * ti - nn * c * ei for ti, ei in zip(t[::-1][1:-1], e[::-1][1:-1])]
    return cima + baixo

def lamina(nome, pts, meia, mat):
    bm = bmesh.new()
    esq = [bm.verts.new((-meia, y, z)) for y, z in pts]; dir_ = [bm.verts.new((meia, y, z)) for y, z in pts]
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((esq[i], esq[j], dir_[j], dir_[i]))
    bm.faces.new(esq[::-1]); bm.faces.new(dir_)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free(); me.materials.append(mat)
    for p in me.polygons: p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(40))
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    return ob

def asa_traseira(M):
    A = ASA
    lamina('asa_principal', perfil(A['corda'], A['ang'], A['y0'], A['z0']), A['meia'], M['pintura'])
    lamina('asa_flap', perfil(A['flap_corda'], A['flap_ang'], A['flap_y0'], A['flap_z0']), A['meia'], M['branco'])
    # placas laterais (com o canto de cima da frente chanfrado)
    for sx in (-1, 1):
        bm = bmesh.new()
        perf = [(1.80, 0.44), (2.17, 0.44), (2.17, 0.90), (1.93, 0.90), (1.80, 0.80)]
        a = [bm.verts.new((sx * A['meia'], y, z)) for y, z in perf]
        b = [bm.verts.new((sx * (A['meia'] + 0.012), y, z)) for y, z in perf]
        bm.faces.new(a[::-1]); bm.faces.new(b)
        for i in range(len(perf)):
            j = (i + 1) % len(perf); bm.faces.new((a[i], a[j], b[j], b[i]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new('asa_placa'); bm.to_mesh(me); bm.free(); me.materials.append(M['pintura'])
        ob = bpy.data.objects.new('asa_placa_' + ('esq' if sx < 0 else 'dir'), me); bpy.context.scene.collection.objects.link(ob)

# ── adesivos: grade de pontos projetada na carroceria (raio por raio), 2 mm acima ─────
def adesivo(nome, img, centro, normal, cima, larg, alt, nx=40, ny=12, desloc=0.0018):
    N = Vector(normal).normalized(); U = (Vector(cima) - N * Vector(cima).dot(N)).normalized()
    R = U.cross(N)
    C = Vector(centro)
    def raio(i, j):
        u = (i / nx - 0.5) * larg; v = (j / ny - 0.5) * alt
        return C + N * 0.6 + R * u + U * v, N
    return projetar(nome, img, raio, nx, ny, desloc)

def adesivo_pneu(nome, img, s, x_fora, yc, zc, r1, r2, n_ang=144, n_rad=4):
    # faixa que dá a volta no flanco do pneu; u = 0,25 fica em cima, lendo pra direita de quem olha
    N = Vector((s, 0, 0))
    def raio(i, j):
        u = i / n_ang; r = r1 + (r2 - r1) * j / n_rad; f = 2 * math.pi * (u - 0.25)
        d = Vector((0, s * math.sin(f), math.cos(f)))
        return Vector((s * (x_fora + 0.5), yc, zc)) + d * r, N
    return projetar(nome, img, raio, n_ang, n_rad, 0.0015)

def projetar(nome, img, raio, nx, ny, desloc):
    sc = bpy.context.scene; dg = bpy.context.evaluated_depsgraph_get()
    pts = {}; dists = {}
    for i in range(nx + 1):
        for j in range(ny + 1):
            o, N = raio(i, j)
            ok, loc, nor, *_ = sc.ray_cast(dg, o, -N, distance=1.2)
            if ok and nor.dot(N) > 0.2:
                pts[i, j] = loc + nor * desloc; dists[i, j] = (o - loc).length
    bm = bmesh.new(); vs = {}; uv = {}
    for k, p in pts.items(): vs[k] = bm.verts.new(p); uv[k] = (k[0] / nx, k[1] / ny)
    camada = bm.loops.layers.uv.new('UVMap')
    for i in range(nx):
        for j in range(ny):
            q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            if all(k in vs for k in q) and max(dists[k] for k in q) - min(dists[k] for k in q) < 0.05:
                f = bm.faces.new([vs[k] for k in q])
                for l, k in zip(f.loops, q): l[camada].uv = uv[k]
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    # material: textura com transparência (recorte), o mesmo verniz da pintura
    m = bpy.data.materials.new('adesivo_' + nome); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    t = nt.nodes.new('ShaderNodeTexImage'); t.image = bpy.data.images.load(os.path.join(ADESIVOS, img))
    t.image.alpha_mode = 'STRAIGHT'
    nt.links.new(t.outputs['Color'], b.inputs['Base Color']); nt.links.new(t.outputs['Alpha'], b.inputs['Alpha'])
    b.inputs['Roughness'].default_value = 0.25; b.inputs['Coat Weight'].default_value = 1.0
    try: m.surface_render_method = 'DITHERED'
    except Exception: pass
    me.materials.append(m)
    print('adesivo', nome, len(me.polygons), 'faces de', nx * ny)
    return ob

def adesivos():
    for lado, sx in (('esq', -1), ('dir', 1)):
        adesivo('voltra_' + lado, 'voltra.png', (sx * 0.4, -0.22, 0.235), (sx, 0, 0), (0, 0, 1), 0.46, 0.115)
        adesivo('norda_' + lado, 'norda.png', (sx * 0.3, 1.05, 0.40), (sx, 0, 0), (0, 0, 1), 0.36, 0.09)
        adesivo('kestrel_' + lado, 'kestrel.png', (sx * 0.5, -1.80, 0.085), (sx, 0, 0), (0, 0, 1), 0.26, 0.065, nx=24, ny=8)
    adesivo('numero12', 'numero12.png', (0, -1.86, 0.2), (0, 0, 1), (0, 1, 0), 0.15, 0.15, nx=16, ny=16)
    # KESTREL (amarelo e vermelho) na lateral do sidepod, onde ficava o adesivo de petróleo do blueprint
    for lado, sx in (('esq', -1), ('dir', 1)):
        adesivo('kestrel_emblema_' + lado, 'kestrel_emblema.png', (sx * 0.62, 0.41, 0.24), (sx * 0.92, -0.39, 0), (0, 0, 1),
                0.33, 0.103, nx=36, ny=10)
    # letras no flanco dos pneus (dos dois lados de cada roda)
    for raiz, (yc, zc, R) in RODAS.items():
        xi, xo = LARGURA[raiz]
        for sx in (-1, 1):
            adesivo_pneu(f'pneu_{raiz.split()[0].replace("#", "")}_{"dir" if sx > 0 else "esq"}', 'pneu_orbita.png',
                         sx, xo, yc, zc, R * 0.68, R * 0.9)
    # LOOV nas placas da asa traseira (por fora) e em cima do plano principal (lido de trás)
    for lado, sx in (('esq', -1), ('dir', 1)):
        adesivo('loov_' + lado, 'loov.png', (sx * 0.4, 2.03, 0.66), (sx, 0, 0), (0, 0, 1), 0.24, 0.075, nx=24, ny=8)
    a = math.radians(ASA['ang'])
    adesivo('loov_asa', 'loov.png', (0, ASA['y0'] + ASA['corda'] * 0.5 * math.cos(a), ASA['z0'] + 0.03),
            (0, -math.sin(a), math.cos(a)), (0, -math.cos(a), -math.sin(a)), 0.56, 0.175, nx=32, ny=10)

if __name__ == '__main__':
    saida = sys.argv[sys.argv.index('--') + 1]; os.makedirs(saida, exist_ok=True)
    montar(); adesivos(); estudio.construir()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(saida, 'carro_loov.blend')))
