# Carro colecionável montado sobre a malha de referência de um .skp (referencia.blend feito por
# porsche911/referencia/malha_skp.py), com as diferenças no estilo "GTA":
#   - sem logos, emblemas e letreiros (ilhas pequenas nas regiões de emblema saem)
#   - rodas próprias (raios por carro, pipeline de simetria radial do Polo), pinças grafite
#   - faróis e lanternas mantidos quase iguais
# Uso: CARRO=civic python carro_generico.py -- saida   (gera saida/carro_loov.blend, com estúdio)
import sys, os
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'polo2019'))
import bpy, bmesh, math, numpy as np
import materiais, rodas, estudio
from carro_loov import mats_extra

# ── configuração por carro ────────────────────────────────────────────────
# mapa: material da referência -> material do carro (None = apaga; função = decide pela posição)
# rodas: centro dos eixos (y), meia bitola, raio e largura do pneu, aro, raios do desenho próprio
# emblemas: caixas (x0, x1, y0, y1, z0, z1) onde ilhas pequenas (logos, letras) saem
def frente(c): return c[1] < -1.7
CARROS = {
    'civic': dict(
        ref='/tmp/claude-0/s/106387107296/scratchpad/refcivic/referencia.blend',
        mapa={'Carro Pintura': 'pintura', 'Carro Plastico': 'plastico', 'Carro Cromado': 'cromo',
              'Carro Refletor Lanterna': 'refletor', 'Carro Vidros Vermelhos': 'lente_vermelha',
              'Carro Vidro Ré': 'lente', 'Carro Interno': 'interno',
              'Carro Vidros': lambda c: 'lente' if frente(c) and c[2] < 0.95 else 'vidro',
              'Carro Metal Vermelho': 'lanterna_interna', 'Carro Metal Lanterna Traseira': 'lanterna_interna',
              'Carro Vidro Laranja': 'ambar', 'Carro Espelhos': 'espelho', 'Placa Branco': None,
              'Carro Pneu': None, 'Carro Roda': None},
        rodas=dict(y=(-1.425, 1.266), meia=0.776, R=0.337, L=0.237, aro=18, raios=6, largura=2.0),
        emblemas=[(-0.16, 0.16, -2.40, -2.05, 0.50, 0.85),    # H da grade
                  (-0.60, 0.60, 1.95, 2.40, 0.70, 1.10)],     # H e "CIVIC" da tampa
    ),
    'gti': dict(
        ref='/tmp/claude-0/s/106387107296/scratchpad/refgti/referencia.blend',
        mapa={'[Color C05]': 'pintura', '[Color B01]': 'pintura', '[Color B06]': 'pintura', 'sem': 'pintura',
              '[Color B04]': 'vidro', '[Color C02]': 'lente', '[Color C03]': 'refletor',
              '[Color C02]1': 'lente_vermelha', '[Color C01]': 'lanterna_interna', '_9': 'cromo',
              '[Color M04]': None,                                                         # logos
              '_34': None, '_30': None, '_43': None, '_24': None, '_33': None, '_44': None, 'nut': None,
              'disc2': None, 'califer': lambda c: None if abs(c[1]) < 1.7 else 'plastico'},
        rodas=dict(y=(-1.264, 1.365), meia=0.759, R=0.321, L=0.256, aro=18, raios=5, largura=2.4),
        emblemas=[(-0.45, 0.45, -2.30, -1.95, 0.48, 0.70),    # logo e letras da grade
                  (-0.50, 0.50, 1.90, 2.30, 0.62, 1.00)],     # logo e letras da tampa
        # a base do logo é da carroceria: fica, como um emblema liso na cor do carro
        manter_pintura=True,
    ),
}
LUZES = ('lente', 'lente_vermelha', 'refletor', 'lanterna_interna', 'ambar', 'lanterna', 'drl')
ORDEM = ['pintura', 'vidro', 'cromo', 'plastico', 'interno', 'lente_vermelha', 'lanterna', 'lanterna_interna',
         'lente', 'drl', 'refletor', 'bloqueio', 'grade', 'ambar', 'espelho']

def categoria(cfg, nome_mat, c):
    m = cfg['mapa'].get(nome_mat, 'plastico')
    return m(c) if callable(m) else m

def dentro(c, caixa):
    x0, x1, y0, y1, z0, z1 = caixa
    return x0 <= c[0] <= x1 and y0 <= c[1] <= y1 and z0 <= c[2] <= z1

def na_roda(c, cfg):
    """Face dentro do volume da roda (pneu, aro, disco, pinça): sai, a roda própria entra."""
    r = cfg['rodas']
    if abs(c[0]) < r['meia'] - r['L'] * 0.5 - 0.10: return False
    return any(math.hypot(c[1] - ye, c[2] - r['R']) < r['R'] * 0.97 for ye in r['y'])

def rodas_proprias(cfg, M):
    r = cfg['rodas']
    col = bpy.data.collections.new('Rodas'); bpy.context.scene.collection.children.link(col)
    for nome, y, x in (('roda_de', r['y'][0], r['meia']), ('roda_dd', r['y'][0], -r['meia']),
                       ('roda_te', r['y'][1], r['meia']), ('roda_td', r['y'][1], -r['meia'])):
        rodas.R_PNEU, rodas.L_PNEU, rodas.R_ARO = r['R'], r['L'], r['aro'] * 0.0254 / 2
        raiz = bpy.data.objects.new(nome, None); col.objects.link(raiz)
        raiz.location = (x, y, r['R'])
        if x < 0: raiz.rotation_euler = (0, 0, math.pi)
        for o in rodas.roda(nome, M):
            for cc in o.users_collection: cc.objects.unlink(o)
            col.objects.link(o)
            if o.name.endswith('_raios') and o.type == 'MESH':
                for v in o.data.vertices: v.co.y *= r['largura']
                o.modifiers['Array'].count = r['raios']
            if o.name.endswith('_pivo_raios'): o.rotation_euler = (2 * math.pi / r['raios'], 0, 0)
            if o.parent is None: o.parent = raiz

def ilhas(bm):
    bm.faces.ensure_lookup_table(); vistos = set()
    for f in bm.faces:
        if f.index in vistos: continue
        ilha = []; pilha = [f]; vistos.add(f.index)
        while pilha:
            g = pilha.pop(); ilha.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in vistos: vistos.add(h.index); pilha.append(h)
        yield ilha

def montar(nome, cor=(0.38, 0.012, 0.018)):
    cfg = CARROS[nome]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(cfg['ref']) as (a, b): b.objects = list(a.objects)
    M = materiais.criar(); mats_extra(M, cor)
    M['interno'] = materiais.principled('interno', (0.03, 0.03, 0.032), rough=0.6)
    M['pinca'] = materiais.principled('pinca', (0.16, 0.16, 0.17), rough=0.35, metal=0.4)
    apagadas = 0
    for ob in b.objects:
        if ob is None or ob.type != 'MESH' or not ob.data.polygons: continue
        me = ob.data; nomes = [m.name if m else 'sem' for m in me.materials] or ['sem']
        bm = bmesh.new(); bm.from_mesh(me)
        apagar = set()
        for f in bm.faces:
            c = f.calc_center_median()
            if categoria(cfg, nomes[min(f.material_index, len(nomes) - 1)], c) is None or na_roda(c, cfg): apagar.add(f)
        # logos e letreiros: ilhas pequenas dentro das regiões de emblema (luzes ficam)
        for ilha in ilhas(bm):
            V = np.array([v.co for g in ilha for v in g.verts]); lo, hi = V.min(0), V.max(0)
            if (hi - lo).max() > 0.30: continue
            cats = {categoria(cfg, nomes[min(g.material_index, len(nomes) - 1)], g.calc_center_median()) for g in ilha}
            if cats & set(LUZES): continue
            if cfg.get('manter_pintura') and cats == {'pintura'}: continue
            if any(dentro(lo, cx) and dentro(hi, cx) for cx in cfg['emblemas']): apagar.update(ilha)
        apagadas += len(apagar)
        bmesh.ops.delete(bm, geom=list(apagar), context='FACES')
        bm.to_mesh(me); bm.free()
        if not me.polygons: bpy.data.objects.remove(ob); continue
        bpy.context.scene.collection.objects.link(ob)
        cats = [categoria(cfg, nomes[min(p.material_index, len(nomes) - 1)], p.center) or 'plastico' for p in me.polygons]
        me.materials.clear()
        for k in ORDEM: me.materials.append(M[k])
        me.polygons.foreach_set('material_index', [ORDEM.index(k) for k in cats])
        for p in me.polygons: p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(35))
        ob.modifiers.new('WN', 'WEIGHTED_NORMAL').keep_sharp = True
    print('faces apagadas', apagadas)
    rodas_proprias(cfg, M)
    return M

if __name__ == '__main__':
    saida = sys.argv[sys.argv.index('--') + 1]; os.makedirs(saida, exist_ok=True)
    montar(os.environ['CARRO']); estudio.construir()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(saida, 'carro_loov.blend')))
