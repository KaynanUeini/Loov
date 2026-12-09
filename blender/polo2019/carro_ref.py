# Carro colecionável montado sobre a malha de referência (superfícies limpas), com as diferenças:
# sem emblemas/letreiros/antena, grade superior própria em colmeia, entradas inferiores em colmeia,
# rodas de 10 raios próprias e retrovisores próprios. Faróis e lanternas mantidos quase iguais.
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, math, numpy as np
import materiais, rodas, estudio
from carro_loov import mats_extra, retrovisores, Poli, DLO, VIDRO_TRAS

REF = '/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend'
INTERIOR = ('steering', 'interior', 'int1', 'int2', 'int3', 'misc2')

def cat_face(nome, mat, c, n):
    """Material de cada face pela peça, pelo material original e pela posição."""
    raiz = nome.split('/')[0].split('.')[0]
    if raiz in INTERIOR: return 'interno' if mat not in ('m_3e6507',) else 'vidro'
    if nome.startswith('cam/Agrupar#28'): return 'lente'
    if nome.startswith('cam/Agrupar#31'): return 'lanterna'
    if raiz == 'cam': return 'lanterna' if (c[1] > 1.5 and c[2] < 0.96 and abs(c[0]) > 0.45) else 'vidro'
    if nome.startswith(('far/Agrupar#1', 'far/Agrupar#25')): return 'plastico' if mat == 'm_406507' else 'refletor'
    if nome.startswith('far/Agrupar#29'): return 'lanterna_interna' if mat == 'm_' else 'lente_vermelha'
    if nome.startswith(('led/Agrupar#2', 'led/Agrupar#26')): return {'m_3d6507': 'drl', 'm_3e6507': 'lente'}.get(mat, 'refletor')
    if raiz == 'led': return {'m_3d6507': 'led_t', 'm_3e6507': 'lente_vermelha'}.get(mat, 'lanterna_interna')
    if nome.startswith('bump_front_o/'): return 'cromo'
    m = {'m_406507': 'plastico', 'm_456507': 'plastico', 'm_446507': 'lente_vermelha', 'm_3e6507': 'lente',
         'm_3d6507': 'cromo', 'm_486507': 'lente_vermelha', 'm_4c6507': 'interno', 'm_4b6507': 'interno'}.get(mat)
    if m: 
        # entradas de ar inferiores dianteiras ganham colmeia própria
        if m == 'plastico' and raiz == 'bump_front_o' and 0.18 < c[2] < 0.47 and n[1] < -0.3: return 'grade'
        return m
    # material padrão: chapa pintada, exceto vidros laterais e traseiro
    if raiz in ('door_rf_ok', 'door_rr_ok', 'body', 'misc') and abs(c[0]) > 0.45 and abs(n[0]) > 0.5:
        if Poli.contains_points(DLO, np.array([[c[1], c[2]]]))[0]:
            return 'plastico' if 0.295 < c[1] < 0.395 else 'vidro'
    if raiz == 'boot_ok' and c[1] > 1.45 and n[1] > 0.3 and Poli.contains_points(VIDRO_TRAS, np.array([[abs(c[0]), c[2]]]))[0]: return 'vidro'
    return 'pintura'

# regiões onde ilhas pequenas (emblemas, letras) são apagadas
EMBLEMAS = [((-0.42, 0.42), (-2.10, -1.80), (0.50, 0.70)),   # grade superior (logo e emblema lateral)
            ((-0.47, 0.47), (1.55, 2.10), (0.72, 0.97))]     # tampa traseira (logo e nome)

def achatar(bm, regiao, anel):
    """Apaga relevo (emblema/letras): leva a região ao plano y = a + b·x + c·z + d·x² ajustado no anel em volta."""
    A = [(1, v.co.x, v.co.z, v.co.x ** 2) for v in bm.verts if anel(v.co) and v.co.y > 1.5]
    y = [v.co.y for v in bm.verts if anel(v.co) and v.co.y > 1.5]
    if len(y) < 6: return
    k = np.linalg.lstsq(np.array(A), np.array(y), rcond=None)[0]
    for v in bm.verts:
        if regiao(v.co) and v.co.y > 1.5: v.co.y = k[0] + k[1] * v.co.x + k[2] * v.co.z + k[3] * v.co.x ** 2

def dentro(c, r): return all(lo <= v <= hi for v, (lo, hi) in zip(c, r))

def montar(cor=(0.38, 0.012, 0.018)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(REF) as (a, b): b.objects = list(a.objects)
    M = materiais.criar(); mats_extra(M, cor)
    M['interno'] = materiais.principled('interno', (0.03, 0.03, 0.032), rough=0.6)
    ORDEM = ['lanterna', 'pintura', 'vidro', 'plastico', 'grade', 'lente', 'lente_vermelha', 'refletor', 'lanterna_interna',
             'drl', 'led_t', 'cromo', 'interno']
    esp = []
    for ob in b.objects:
        if ob is None or ob.type != 'MESH' or ob.name.startswith('wheel'): continue
        me = ob.data; bpy.context.scene.collection.objects.link(ob)
        nomes_mat = [m.name for m in me.materials]
        bm = bmesh.new(); bm.from_mesh(me)
        raiz = ob.name.split('/')[0].split('.')[0]
        # retrovisor original (parte da porta, além da carroceria) e antena: fora
        apagar = [f for f in bm.faces if (raiz == 'door_rf_ok' and min(abs(v.co.x) for v in f.verts) > 0.885)
                  or max(v.co.z for v in f.verts) > 1.402]
        if raiz == 'door_rf_ok':
            esp += [tuple(v.co) for f in apagar for v in f.verts if v.co.x > 0]
        # emblemas: ilhas pequenas dentro das regiões
        bm.faces.ensure_lookup_table(); vistos = set()
        for f in bm.faces:
            if f.index in vistos: continue
            ilha = []; pilha = [f]; vistos.add(f.index)
            while pilha:
                g = pilha.pop(); ilha.append(g)
                for e in g.edges:
                    for h in e.link_faces:
                        if h.index not in vistos: vistos.add(h.index); pilha.append(h)
            V = np.array([v.co for g in ilha for v in g.verts]); lo, hi = V.min(0), V.max(0)
            if (hi - lo).max() < 0.22 and any(dentro(lo, r) and dentro(hi, r) for r in EMBLEMAS) and raiz not in INTERIOR \
               and not ob.name.startswith(('far', 'led', 'cam')):
                apagar += ilha
        # grade superior: tudo que cabe inteiro na caixa sai (logo, emblema, barras); a grade nova fica no lugar
        if not ob.name.startswith(('far', 'led')):
            apagar += [f for f in bm.faces if all(abs(v.co.x) < 0.40 and 0.505 < v.co.z < 0.685 and v.co.y < -1.86 for v in f.verts)]
        if raiz == 'boot_ok':   # letras do nome na tampa: faces minúsculas que só existem do lado +x
            apagar += [f for f in bm.faces if f.calc_area() < 3e-5 and f.calc_center_median().y > 1.7
                       and 0.15 < f.calc_center_median().x < 0.62 and 0.64 < f.calc_center_median().z < 0.92]
        if raiz == 'led':   # letreiro com o nome do modelo na tampa
            apagar += [f for f in bm.faces if all(abs(v.co.x) < 0.47 and v.co.y > 1.5 and 0.66 < v.co.z < 0.92 for v in f.verts)]
        bmesh.ops.delete(bm, geom=list(set(apagar)), context='FACES')
        bm.to_mesh(me); bm.free()
        cats = []
        for p in me.polygons:
            mat = nomes_mat[p.material_index] if nomes_mat else 'm_'
            cats.append(cat_face(ob.name, mat, p.center, p.normal))
        me.materials.clear()
        for k in ORDEM: me.materials.append(M[k])
        me.polygons.foreach_set('material_index', [ORDEM.index(k) for k in cats])
        for p in me.polygons: p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(35))
        ob.modifiers.new('WN', 'WEIGHTED_NORMAL').keep_sharp = True
    # grade superior própria (placa em colmeia recuada no vão do emblema/grade)
    bm = bmesh.new()
    xs = np.linspace(-0.40, 0.40, 17); zs = np.linspace(0.515, 0.672, 5)
    vs = [[bm.verts.new((x, -1.975 + 0.06 * (x / 0.4) ** 2, z)) for z in zs] for x in xs]
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1): bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
    me = bpy.data.meshes.new('grade_loov'); bm.to_mesh(me); bm.free(); me.materials.append(M['grade'])
    g = bpy.data.objects.new('grade_loov', me); bpy.context.scene.collection.objects.link(g)
    retrovisores(np.array(esp), M)
    rodas.construir(M)
    return M

if __name__ == '__main__':
    saida = sys.argv[sys.argv.index('--') + 1]; os.makedirs(saida, exist_ok=True)
    montar(); estudio.construir()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(saida, 'carro_loov.blend')))
