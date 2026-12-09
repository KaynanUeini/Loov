# Esportivo colecionável (base: 911 Carrera 2012, geração 991) montado sobre a malha de
# referência do .skp, com diferenças no estilo "GTA" (reconhecível, mas não igual):
#   - sem brasão no capô, sem logo nas rodas, sem letreiro na traseira
#   - rodas próprias de 7 raios largos, calota lisa e pinças grafite
#   - retrovisores próprios (concha arredondada)
#   - entradas de ar dianteiras e grade do motor em colmeia (no lugar das aletas)
#   - faróis e lanternas mantidos quase iguais
# Uso: python carro_911.py -- saida   (gera saida/carro_loov.blend, com estúdio)
import sys, os
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh, math, numpy as np
import materiais, rodas, estudio
from carro_loov import mats_extra, retrovisores

REF = os.environ.get('REF911', '/tmp/claude-0/s/106387107296/scratchpad/ref911/referencia.blend')

# Medidas do 911 (991, 2012), em metros, conferidas na referência
D = dict(comprimento=4.491, largura=1.808, altura=1.292, entre_eixos=2.450,
         y_eixo_d=-1.240, y_eixo_t=1.210, meia_bitola_d=0.780, meia_bitola_t=0.775,
         pneu_d=(0.335, 0.235), pneu_t=(0.352, 0.285), aro_pol=19)

# material da referência -> material do carro (None = apagar)
MAPA = {'body color 911 991': 'pintura', 'glass window': 'vidro', 'chrome': 'cromo', 'plastic black': 'plastico',
        'internal': 'interno', 'light red': 'lente_vermelha', 'light red led': 'lanterna', 'metal red': 'lanterna_interna',
        'glass rear lamp': 'lente_vermelha', 'glass lamp': 'lente', 'glass lamp lens': 'lente', 'light': 'drl',
        'metal 1': 'refletor', 'metal 2': 'cromo', 'metal grill': 'bloqueio', 'sem': 'bloqueio', 'porsche logo': None}
ORDEM = ['pintura', 'vidro', 'cromo', 'plastico', 'interno', 'lente_vermelha', 'lanterna', 'lanterna_interna', 'lente',
         'drl', 'refletor', 'bloqueio', 'grade']

# peças que saem inteiras: rodas originais, retrovisores originais, letreiros e brasão
FORA_RAIZ = ('Gruppe#3',)
FORA_PECA = ('Group#35', 'Group#38', 'Group#36', 'Group#39', 'Group#37', 'Group#40',   # retrovisores
             'Group#44', 'Group#29',                                                    # letreiro traseiro
             'porsche logo')                                                            # brasão do capô (com o aro cromado)
# aberturas que recebem colmeia: (x0, x1, z0, z1, y_plano) — os dois lados são espelhados em x
ENTRADAS = [(0.43, 0.78, 0.255, 0.405, -2.02),     # laterais do para-choque
            (-0.29, 0.29, 0.255, 0.350, -2.18)]   # central

def peca(nome): return nome.split('/')[-1].split('.')[0]

def dentro_entrada(c):
    for x0, x1, z0, z1, _ in ENTRADAS:
        if x0 < 0:
            if x0 <= c[0] <= x1 and z0 <= c[2] <= z1 and c[1] < -1.85: return True
        elif x0 <= abs(c[0]) <= x1 and z0 <= c[2] <= z1 and c[1] < -1.80: return True
    return False

def placa_colmeia(nome, x0, x1, z0, z1, y, M, curva=0.0):
    """Placa recuada com material de colmeia; curva acompanha o para-choque em planta."""
    bm = bmesh.new(); xs = np.linspace(x0, x1, 12); zs = np.linspace(z0, z1, 4)
    vs = [[bm.verts.new((x, y + curva * ((x - (x0 + x1) / 2) / max(1e-6, (x1 - x0) / 2)) ** 2, z)) for z in zs] for x in xs]
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1): bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
    me = bpy.data.meshes.new(nome); bm.to_mesh(me); bm.free(); me.materials.append(M['grade'])
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    return ob

def rodas_proprias(M):
    """Rodas de 7 raios largos (as do Polo têm 10 em V): mesmo pipeline de simetria radial."""
    col = bpy.data.collections.new('Rodas'); bpy.context.scene.collection.children.link(col)
    for nome, y, x, (R, L) in (('roda_de', D['y_eixo_d'], D['meia_bitola_d'], D['pneu_d']),
                               ('roda_dd', D['y_eixo_d'], -D['meia_bitola_d'], D['pneu_d']),
                               ('roda_te', D['y_eixo_t'], D['meia_bitola_t'], D['pneu_t']),
                               ('roda_td', D['y_eixo_t'], -D['meia_bitola_t'], D['pneu_t'])):
        rodas.R_PNEU, rodas.L_PNEU, rodas.R_ARO = R, L, D['aro_pol'] * 0.0254 / 2
        raiz = bpy.data.objects.new(nome, None); col.objects.link(raiz)
        raiz.location = (x, y, R)
        if x < 0: raiz.rotation_euler = (0, 0, math.pi)
        for o in rodas.roda(nome, M):
            for c in o.users_collection: c.objects.unlink(o)
            col.objects.link(o)
            if o.name.endswith('_raios') and o.type == 'MESH':
                for v in o.data.vertices: v.co.y *= 1.75          # raio mais largo
                o.modifiers['Array'].count = 7
            if o.name.endswith('_pivo_raios'): o.rotation_euler = (2 * math.pi / 7, 0, 0)
            if o.parent is None: o.parent = raiz

def montar(cor=(0.38, 0.012, 0.018)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(REF) as (a, b): b.objects = list(a.objects)
    M = materiais.criar(); mats_extra(M, cor)
    M['interno'] = materiais.principled('interno', (0.03, 0.03, 0.032), rough=0.6)
    M['pinca'] = materiais.principled('pinca', (0.16, 0.16, 0.17), rough=0.35, metal=0.4)   # grafite
    esp = []
    for ob in b.objects:
        if ob is None or ob.type != 'MESH': continue
        if ob.name.startswith(FORA_RAIZ) or ('Gruppe#3/' in ob.name): continue
        if peca(ob.name) in FORA_PECA:
            if peca(ob.name) == 'Group#35': esp = [tuple(v.co) for v in ob.data.vertices]
            continue
        me = ob.data; bpy.context.scene.collection.objects.link(ob)
        nomes_mat = [m.name for m in me.materials]
        bm = bmesh.new(); bm.from_mesh(me)
        apagar = []
        for f in bm.faces:
            nm = nomes_mat[f.material_index] if nomes_mat else 'sem'
            if MAPA.get(nm, 'pintura') is None: apagar.append(f); continue
            # aletas das entradas de ar dianteiras saem (a colmeia entra no lugar)
            if peca(ob.name) in ('Group#81', 'Group#57', 'Group#54', 'Group#24') and dentro_entrada(f.calc_center_median()):
                apagar.append(f)
        bmesh.ops.delete(bm, geom=list(set(apagar)), context='FACES')
        bm.to_mesh(me); bm.free()
        cats = [MAPA.get(nomes_mat[p.material_index] if nomes_mat else 'sem', 'pintura') for p in me.polygons]
        # grade do motor (aletas na cor do carro na tampa traseira) vira colmeia escura
        if peca(ob.name) == 'Group#18': cats = ['grade'] * len(cats)
        me.materials.clear()
        for k in ORDEM: me.materials.append(M[k])
        me.polygons.foreach_set('material_index', [ORDEM.index(k) for k in cats])
        for p in me.polygons: p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(35))
        ob.modifiers.new('WN', 'WEIGHTED_NORMAL').keep_sharp = True
    # colmeia recuada nas entradas de ar, com bloqueio preto atrás
    for x0, x1, z0, z1, y in ENTRADAS:
        lados = [(x0, x1)] if x0 < 0 else [(x0, x1), (-x1, -x0)]
        for a, c in lados:
            placa_colmeia('colmeia', a, c, z0, z1, y + 0.03, M, curva=0.0 if x0 < 0 else 0.0)
    if esp: retrovisores(np.array(esp), M)
    rodas_proprias(M)
    return M

if __name__ == '__main__':
    saida = sys.argv[sys.argv.index('--') + 1]; os.makedirs(saida, exist_ok=True)
    montar(); estudio.construir()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(saida, 'carro_loov.blend')))
