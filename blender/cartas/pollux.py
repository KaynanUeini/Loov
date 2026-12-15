# Pollux: reforma do hatch das Cartas (o carro_loov.blend montado por polo2019/carro_ref.py).
# Mudanças, com o Polo 2021 de ddiaz-design no Sketchfab só como referência visual (aquele modelo
# não entra aqui: a licença dele não permite uso comercial):
#  - grade dianteira nova: fundo preto brilhante recuado, três réguas horizontais e um friso cromado
#    embaixo, fechando o vão entre os faróis (antes era uma tela plana com sobras do miolo atrás);
#  - sem as sobras do miolo da grade original (peças internas que apareciam pelo vão);
#  - lanternas com lente vermelha translúcida (o desenho interno, que existia, fica à mostra);
#  - coluna B (entre as portas) num preto brilhante só, com a divisa reta: antes era um mosaico
#    de triângulos de vidro e de plástico cinza (a malha é cortada em planos antes de pintar);
#  - retrovisores novos: concha arredondada com a face de trás plana (espelho) e pé preto;
#  - sem placas (os carros das Cartas não têm placa).
# Eixos das Cartas: frente em -y, x pra direita, z pra cima, pneus no chão (z = 0).
# Uso: blender -b -P pollux.py -- <carro_loov.blend de entrada> <pasta de saída> → <saída>/carro_loov.blend
import sys, os, math
import bpy, bmesh
import numpy as np

args = sys.argv[sys.argv.index('--') + 1:]
ENTRADA, SAIDA = os.path.abspath(args[0]), os.path.abspath(args[1])
os.makedirs(SAIDA, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=ENTRADA)
M = bpy.data.materials

# ── vão da grade: medidas tiradas da malha (para-choque embaixo, faixa da carroceria em cima) ─
Z_DIFUSOR = 0.31                # altura do difusor traseiro
X_VAO = 0.415                 # meia largura entre os faróis
Z_BAIXO, Z_CIMA = 0.519, 0.636
def Z_SOB_FAROL(x):
    """Altura de baixo do friso sob o farol (a borda recortada do para-choque fica acima dela)."""
    return 0.488
def y_frente(x, z):
    """Superfície da frente no vão: curva em x, inclinada entre o para-choque e a faixa de cima."""
    t = (z - Z_BAIXO) / (Z_CIMA - Z_BAIXO)
    yb = -1.986 + 0.39 * x * x; yc = -1.946 + 0.20 * x * x
    return yb + (yc - yb) * t

# ── sobras do miolo da grade original: fora (só o que está no vão, os faróis ficam) ─────────
SOBRAS = ('int2', 'int3', 'misc', 'misc2', 'interior')
for o in bpy.data.objects:
    if o.type != 'MESH' or o.name.split('.')[0] not in SOBRAS: continue
    bm = bmesh.new(); bm.from_mesh(o.data)
    fora = [f for f in bm.faces if all(abs(v.co.x) < X_VAO and v.co.y < -1.70 and 0.44 < v.co.z < 0.70 for v in f.verts)]
    if fora:
        print('miolo', o.name, len(fora)); bmesh.ops.delete(bm, geom=fora, context='FACES'); bm.to_mesh(o.data)
    bm.free()
velha = bpy.data.objects.get('grade_loov')
if velha: bpy.data.objects.remove(velha, do_unlink=True)

# ── materiais da grade ───────────────────────────────────────────────────────────────────
def principled(nome, cor, rough, metal=0.0, coat=0.0):
    m = bpy.data.materials.new(nome); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*cor, 1); b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal; b.inputs['Coat Weight'].default_value = coat
    return m
preto = principled('plastico_brilho', (0.012, 0.012, 0.014), 0.18, coat=0.6)
fundo = principled('grade_fundo', (0.006, 0.006, 0.007), 0.5)
fosco = principled('plastico_fosco', (0.004, 0.004, 0.0045), 0.6)
cromo = M.get('cromo') or principled('cromo', (0.9, 0.9, 0.92), 0.08, metal=1.0)

def malha(nome, mat, construir):
    bm = bmesh.new(); construir(bm)
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free(); me.materials.append(mat)
    for p in me.polygons: p.use_smooth = True
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    return ob

XS = np.linspace(-X_VAO - 0.01, X_VAO + 0.01, 41)
def fundo_grade(bm):
    # caixa aberta pra frente: fundo 2,2 cm atrás da superfície, com paredes até a frente
    zs = np.linspace(Z_BAIXO - 0.012, Z_CIMA + 0.008, 9)
    fu = [[bm.verts.new((x, y_frente(x, z) + 0.022, z)) for z in zs] for x in XS]
    for i in range(len(XS) - 1):
        for j in range(len(zs) - 1): bm.faces.new((fu[i][j], fu[i + 1][j], fu[i + 1][j + 1], fu[i][j + 1]))
    # paredes de cima e de baixo
    for j, z in ((0, zs[0]), (len(zs) - 1, zs[-1])):
        fr = [bm.verts.new((x, y_frente(x, z) - 0.004, z)) for x in XS]
        for i in range(len(XS) - 1): bm.faces.new((fu[i][j], fu[i + 1][j], fr[i + 1], fr[i]))

def regua(z0, alt, prof, recuo=0.0, fim=X_VAO - 0.012):
    """Régua horizontal arredondada que acompanha a curva da frente (seção em D)."""
    def f(bm):
        n = 10; anel = []
        xs = np.linspace(-fim, fim, 61)
        for x in xs:
            zc = z0 + alt / 2; y0 = y_frente(x, zc) + recuo
            sec = []
            for k in range(n + 1):
                a = math.pi * k / n - math.pi / 2          # -90°..90°: de baixo pra cima, pela frente
                sec.append(bm.verts.new((x, y0 + prof * (1 - math.cos(a)) - prof, zc + alt / 2 * math.sin(a))))
            # costas retas (fecha a seção)
            anel.append(sec)
        for i in range(len(xs) - 1):
            for k in range(n):
                bm.faces.new((anel[i][k], anel[i][k + 1], anel[i + 1][k + 1], anel[i + 1][k]))
            bm.faces.new((anel[i][n], anel[i][0], anel[i + 1][0], anel[i + 1][n]))
        bm.faces.new(anel[0][::-1]); bm.faces.new(anel[-1])
    return f

malha('grade_fundo', fundo, fundo_grade)

# ── frisos pretos: a borda de cima do para-choque sob os faróis (recortada em dentes, com
# vãos atrás) e a faixa da carroceria entre a grade e o capô viram plástico preto brilhante ──
def troca_mat(nome_obj, regiao, mat):
    o = bpy.data.objects.get(nome_obj)
    if not o: return
    me = o.data
    if mat.name not in [m.name for m in me.materials if m]: me.materials.append(mat)
    k = [m.name if m else '' for m in me.materials].index(mat.name); n = 0
    for p in me.polygons:
        c = p.center
        if me.materials[p.material_index] and me.materials[p.material_index].name == 'pintura' and regiao(c):
            p.material_index = k; n += 1
    print('friso', nome_obj, n)
# (fosco: a malha dessa borda é serrilhada e, brilhante, refletia a luz em dentes)
troca_mat('bump_front_o', lambda c: c.y < -1.75 and abs(c.x) < 0.62 and c.z > Z_SOB_FAROL(abs(c.x)), fosco)
# fundo preto atrás da faixa recortada (pelos vãos dos dentes aparecia o chão do estúdio)
def fundo_faixa(bm):
    # fica 1 cm atrás do fim do lábio do para-choque (entre ele e a base do farol havia um vão aberto)
    pc = bpy.data.objects['bump_front_o'].data.vertices
    P = np.array([v.co[:] for v in pc]); P = P[(P[:, 1] < -1.6) & (P[:, 2] > 0.49) & (P[:, 2] < 0.545)]
    xs = np.linspace(-0.64, 0.64, 65); ys = []
    for x in xs:
        q = P[abs(P[:, 0] - x) < 0.03]
        ys.append((q[:, 1].max() if len(q) else -1.85) + 0.01)
    ys = np.convolve(np.pad(ys, 2, mode='edge'), np.ones(5) / 5, mode='valid')   # suaviza
    zs = (Z_SOB_FAROL(0) - 0.01, 0.57)
    col = [[bm.verts.new((x, y, z)) for z in zs] for x, y in zip(xs, ys)]
    for i in range(len(xs) - 1): bm.faces.new((col[i][0], col[i + 1][0], col[i + 1][1], col[i][1]))
malha('faixa_fundo', fundo, fundo_faixa)
troca_mat('body', lambda c: c.y < -1.85 and abs(c.x) < X_VAO + 0.03 and 0.625 < c.z < 0.672, preto)
for k, z in enumerate((0.566, 0.594, 0.622)):
    malha('grade_regua', preto, regua(z - 0.006, 0.011, 0.010, recuo=0.004))
malha('grade_friso', cromo, regua(Z_BAIXO + 0.012, 0.012, 0.009, recuo=0.0, fim=X_VAO + 0.005))
malha('grade_regua', preto, regua(Z_BAIXO + 0.030, 0.011, 0.010, recuo=0.004))

# ── coluna B: faixa reta preta brilhante entre o vidro da frente e o de trás ───────────────
# O vão dos vidros laterais (DLO, em y × z) é o mesmo usado na montagem (polo2019/carro_loov.py).
DLO = np.array([(-0.70, 0.93), (-0.45, 1.085), (-0.20, 1.238), (0.0, 1.282), (1.0, 1.287), (1.15, 1.245),
                (1.36, 1.065), (1.30, 1.0), (0.30, 0.958), (-0.70, 0.93)])
Y_COLUNA = (0.295, 0.395)
def no_vao(y, z):
    """Ponto (y, z) dentro do polígono do vão dos vidros (raio horizontal)."""
    dentro = False
    for (y1, z1), (y2, z2) in zip(DLO[:-1], DLO[1:]):
        if (z1 > z) != (z2 > z) and y < y1 + (z - z1) * (y2 - y1) / (z2 - z1): dentro = not dentro
    return dentro
vidro = M.get('vidro_escuro')
LATERAIS = ('door_rf_ok', 'door_rr_ok', 'body', 'misc')
for o in bpy.data.objects:
    if o.type != 'MESH' or o.name.split('.')[0] not in LATERAIS: continue
    lateral = lambda f: abs(f.calc_center_median().x) > 0.45 and abs(f.normal.x) > 0.5 and f.calc_center_median().z > 0.88
    for yc in Y_COLUNA:
        bm = bmesh.new(); bm.from_mesh(o.data)
        fs = [f for f in bm.faces if lateral(f)]
        if fs:
            geom = list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts}) + fs
            bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, yc, 0), plane_no=(0, 1, 0))
            bm.to_mesh(o.data)
        bm.free()
    me = o.data; nomes = [m.name if m else '' for m in me.materials]
    for mat in (preto, vidro):
        if mat.name not in nomes: me.materials.append(mat); nomes.append(mat.name)
    ip, iv = nomes.index(preto.name), nomes.index(vidro.name); n = 0
    for p in me.polygons:
        c = p.center
        if abs(c.x) < 0.45 or abs(p.normal.x) < 0.5 or nomes[p.material_index] not in ('plastico', 'vidro_escuro'): continue
        if not no_vao(c.y, c.z): continue
        p.material_index = ip if Y_COLUNA[0] < c.y < Y_COLUNA[1] else iv; n += 1
    print('coluna', o.name, n)

# ── retrovisores novos ───────────────────────────────────────────────────────────────────
for o in [o for o in bpy.data.objects if o.name.startswith('retrovisor')]:
    bpy.data.objects.remove(o, do_unlink=True)
# toco do retrovisor original que sobrou na porta (a montagem só cortou o que passava de
# |x| = 0,885): sai tudo o que fica mais de 6 mm pra fora da chapa da porta na região do
# espelho. A chapa vai fechando pra cima (|x| medido na porta, longe do espelho).
CHAPA_Z, CHAPA_X = (0.82, 0.86, 0.90, 0.95, 1.00, 1.12), (0.815, 0.800, 0.790, 0.745, 0.730, 0.705)
for o in bpy.data.objects:
    if o.type != 'MESH' or not o.name.startswith('door_rf_ok'): continue
    bm = bmesh.new(); bm.from_mesh(o.data)
    def toco(f):
        c = f.calc_center_median()
        return -0.80 < c.y < -0.30 and 0.86 < c.z < 1.12 and abs(c.x) > np.interp(c.z, CHAPA_Z, CHAPA_X) + 0.006
    fora = [f for f in bm.faces if toco(f)]
    print('toco', o.name, len(fora)); bmesh.ops.delete(bm, geom=fora, context='FACES'); bm.to_mesh(o.data); bm.free()
espelho = M.get('espelho') or principled('espelho', (0.9, 0.92, 0.95), 0.02, metal=1.0)
pintura = M['pintura']
def retrovisor(sx):
    X0, X1 = 0.83, 1.025                    # da porta até a ponta
    YT, ZC = -0.455, 0.968                  # face de trás (espelho) e centro em altura
    PROF, ALT = 0.105, 0.125                # fundo (frente arredondada) e altura
    N = 28; secs = []
    bm = bmesh.new()
    for t in np.linspace(0, 1, 13):
        x = X0 + (X1 - X0) * t
        k = 0.72 + 0.28 * math.sin(min(t / 0.35, 1) * math.pi / 2)          # mais fino junto à porta
        if t > 0.72: k *= math.sqrt(max(1 - ((t - 0.72) / 0.28) ** 2, 0.04))  # ponta arredondada
        anel = []
        for a in np.linspace(0, 2 * math.pi, N, endpoint=False):
            c, s_ = math.cos(a), math.sin(a)
            # frente (y menor) em superelipse; trás quase plana (face do espelho)
            fy = math.copysign(abs(c) ** 0.55, c)
            y = YT - PROF * k * (0.5 - 0.5 * fy) if c < 0 else YT - PROF * k * 0.5 * (1 - fy ** 6) * 0.25 - 0.004
            z = ZC + ALT * k * 0.5 * math.copysign(abs(s_) ** 0.7, s_) - 0.006 * t
            anel.append(bm.verts.new((sx * x, y, z)))
        secs.append(anel)
    for a_, b_ in zip(secs[:-1], secs[1:]):
        for k in range(N): bm.faces.new((a_[k], a_[(k + 1) % N], b_[(k + 1) % N], b_[k]))
    bm.faces.new(secs[-1]); bm.faces.new(secs[0][::-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new('retrovisor'); bm.to_mesh(me); bm.free()
    me.materials.append(pintura); me.materials.append(espelho)
    for p in me.polygons:
        p.use_smooth = True
        if p.normal.y > 0.9 and 0.86 < abs(p.center.x) < 1.0: p.material_index = 1   # espelho atrás
    ob = bpy.data.objects.new('retrovisor', me); bpy.context.scene.collection.objects.link(ob)
    ob.modifiers.new('Sub', 'SUBSURF').levels = 2
    # pé: lâmina preta da porta até a concha, na parte de baixo
    def pe(bm):
        xs = (0.785, X0 + 0.04); ys = (YT - 0.085, YT - 0.02); zs = (ZC - 0.05, ZC - 0.02)
        v = [[[bm.verts.new((sx * x, y, z)) for z in zs] for y in ys] for x in xs]
        q = lambda a, b, c, d: bm.faces.new((a, b, c, d))
        q(v[0][0][0], v[1][0][0], v[1][1][0], v[0][1][0]); q(v[0][0][1], v[0][1][1], v[1][1][1], v[1][0][1])
        q(v[0][0][0], v[0][0][1], v[1][0][1], v[1][0][0]); q(v[0][1][0], v[1][1][0], v[1][1][1], v[0][1][1])
        q(v[0][0][0], v[0][1][0], v[0][1][1], v[0][0][1]); q(v[1][0][0], v[1][0][1], v[1][1][1], v[1][1][0])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    p_ = malha('retrovisor_pe', preto, pe)
    p_.modifiers.new('Bevel', 'BEVEL').width = 0.008
retrovisor(1); retrovisor(-1)
# base do espelho: placa preta brilhante rente à porta, na linha da janela, cobrindo o que
# restou do toco; o pé do retrovisor sai dela
def base_espelho(sx):
    # trapézio: mais alto na frente (vira a "vela" do canto da janela), baixo atrás
    def f(bm):
        ys = np.linspace(-0.79, -0.47, 17)
        v = []
        for y in ys:
            topo = np.interp(y, (-0.79, -0.47), (0.995, 0.950))
            col = []
            for k, z in enumerate(np.linspace(0.872, topo, 7)):
                bojo = 0.004 * math.sin(math.pi * k / 6)
                col.append(bm.verts.new((sx * (np.interp(z, CHAPA_Z, CHAPA_X) + 0.007 + bojo), y, z)))
            v.append(col)
        for i in range(len(ys) - 1):
            for j in range(6): bm.faces.new((v[i][j], v[i + 1][j], v[i + 1][j + 1], v[i][j + 1]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = malha('retrovisor_base', preto, f)
    ob.modifiers.new('Esp', 'SOLIDIFY').thickness = 0.004
base_espelho(1); base_espelho(-1)

# ── antena do teto (barbatana): preta, como o friso (saía cinza clara) ──────────────────────
o = bpy.data.objects.get('int2')
if o:
    me = o.data
    if preto.name not in [m.name for m in me.materials if m]: me.materials.append(preto)
    k = [m.name if m else '' for m in me.materials].index(preto.name)
    for p in me.polygons:
        c = p.center
        if abs(c.x) < 0.1 and c.z > 1.33 and 0.5 < c.y < 1.5: p.material_index = k

# ── lanternas: lente vermelha semitransparente (o desenho de dentro aparece). Com transmissão
# de vidro a lente fina deixava passar a luz do estúdio e a lanterna saía branca de trás.
b = M['lanterna'].node_tree.nodes['Principled BSDF']
b.inputs['Transmission Weight'].default_value = 0.0
b.inputs['Base Color'].default_value = (0.55, 0.015, 0.015, 1)
b.inputs['Roughness'].default_value = 0.05
b.inputs['Emission Strength'].default_value = 0.0
b.inputs['Coat Weight'].default_value = 0.0
b.inputs['Alpha'].default_value = 0.35
M['lanterna'].surface_render_method = 'BLENDED'

# ── para-choque traseiro: a parte de baixo (difusor) em plástico preto fosco ───────────────
# a malha das quinas é de triângulos grandes e irregulares: corta com planos antes de pintar,
# pra divisa sair reta (z = Z_DIFUSOR no meio; nas quinas, que têm vãos, sobe 4,5 cm)
Z_QUINA, X_QUINA = Z_DIFUSOR + 0.045, 0.70
def corta(o, co, no, filtro):
    bm = bmesh.new(); bm.from_mesh(o.data)
    geom = [f for f in bm.faces if f.calc_center_median().y > 1.6 and filtro(f.calc_center_median())]
    geom = list({e for f in geom for e in f.edges}) + list({v for f in geom for v in f.verts}) + geom
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=no)
    bm.to_mesh(o.data); bm.free()
tras = bpy.data.objects['bump_rear_ok']
corta(tras, (0, 0, Z_DIFUSOR), (0, 0, 1), lambda c: True)
corta(tras, (0, 0, Z_QUINA), (0, 0, 1), lambda c: abs(c.x) > X_QUINA - 0.05)
for sx in (1, -1):
    corta(tras, (sx * X_QUINA, 0, 0), (1, 0, 0), lambda c: Z_DIFUSOR - 0.02 < c.z < Z_QUINA + 0.02)
troca_mat('bump_rear_ok', lambda c: c.y > 1.6 and (c.z < Z_DIFUSOR if abs(c.x) < X_QUINA else c.z < Z_QUINA), fosco)

bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SAIDA, 'carro_loov.blend'))
print('ok', len([o for o in bpy.data.objects if o.type == 'MESH']), 'peças')
