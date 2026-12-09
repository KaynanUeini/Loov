# Ajusta a casca guia (cage) à superfície do Polo de referência (.skp convertido).
# O limite do Subsurf é linear nos vértices do cage: S = W·C. Calculamos W por perturbação,
# lançamos raios do lado de fora ao longo da normal para achar o alvo na referência e
# resolvemos mínimos quadrados com regularização (Laplaciano do deslocamento).
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np, mathutils
from mathutils.bvhtree import BVHTree
import casca
from casca import NP
from medidas import D

REF = '/tmp/claude-0/s/106387107296/scratchpad/ref/referencia.blend'
EXCLUI = ('wheel', 'steering', 'interior', 'int1', 'int3', 'misc2', 'int2')

def bvh_referencia():
    with bpy.data.libraries.load(REF) as (src, dst):
        dst.objects = list(src.objects)
    V, F = [], []
    for ob in dst.objects:
        if ob is None or ob.type != 'MESH' or ob.name.startswith(EXCLUI): continue
        me = ob.data; base = len(V)
        V += [tuple(v.co) for v in me.vertices]
        F += [tuple(base + i for i in p.vertices) for p in me.polygons]
    return BVHTree.FromPolygons(V, F, epsilon=0.0)

def grade(guia):
    """Grade (u,v) do limite (metade x>=0) como na classe Superficie."""
    dg = bpy.context.evaluated_depsgraph_get(); ev = guia.evaluated_get(dg); me = ev.to_mesh()
    n = len(me.vertices); co = np.empty(n * 3); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
    uvl = me.uv_layers.active.data; luv = np.empty(len(uvl) * 2); uvl.foreach_get('uv', luv)
    lv = np.empty(len(me.loops), dtype=np.int64); me.loops.foreach_get('vertex_index', lv)
    uv = np.zeros((n, 2)); uv[lv] = luv.reshape(-1, 2); ev.to_mesh_clear()
    Nu = (len(guia.data.vertices) // NP - 1) * 16 + 1; Nv = (NP - 1) * 16 + 1
    G = np.zeros((Nu, Nv, 3)); iu = np.rint(uv[:, 0] * (Nu - 1)).astype(int); iv = np.rint(uv[:, 1] * (Nv - 1)).astype(int)
    lado = co[:, 0] >= -1e-6; G[iu[lado], iv[lado]] = co[lado]
    return G

def ler_cage(guia):
    c = np.empty(len(guia.data.vertices) * 3); guia.data.vertices.foreach_get('co', c); return c.reshape(-1, 3)
def por_cage(guia, C):
    guia.data.vertices.foreach_set('co', C.ravel()); guia.data.update(); bpy.context.view_layer.update()

PASSO = 4   # amostra 1 a cada 4 pontos da grade do limite
def amostra(G): return G[::PASSO, ::PASSO].reshape(-1, 3)

def matriz_W(guia, C0):
    """W[k] = derivada das amostras em relação ao vértice k (escalar, igual para y/z; x à parte)."""
    S0 = amostra(grade(guia)); nv = len(C0); eps = 1e-3
    Wyz = np.zeros((len(S0), nv)); Wx = np.zeros((len(S0), nv))
    for k in range(nv):
        C = C0.copy(); C[k, 1] += eps; por_cage(guia, C); Wyz[:, k] = (amostra(grade(guia))[:, 1] - S0[:, 1]) / eps
        if C0[k, 0] > 1e-6:
            C = C0.copy(); C[k, 0] += eps; por_cage(guia, C); Wx[:, k] = (amostra(grade(guia))[:, 0] - S0[:, 0]) / eps
    por_cage(guia, C0)
    return Wx, Wyz

def normais(G):
    Gu = np.gradient(G, axis=0); Gv = np.gradient(G, axis=1); N = np.cross(Gu, Gv)
    L = np.linalg.norm(N, axis=2, keepdims=True); L[L == 0] = 1; return N / L

def alvos(bvh, P, N):
    T = np.full_like(P, np.nan); fora = 0.14
    yd, yt, ze, rc = D['y_eixo_d'], D['y_eixo_t'], D['z_eixo'], D['raio_caixa']
    for i, (p, n) in enumerate(zip(P, N)):
        # dentro do vão da roda não há chapa na referência: só limita a largura da carroceria
        if p[0] > 0.5 and min(np.hypot(p[1] - ye, p[2] - ze) for ye in (yd, yt)) < rc + 0.02:
            if p[0] > 0.862: T[i] = (0.862, p[1], p[2])
            continue
        o = mathutils.Vector(p + n * fora)
        hit, nh, _, dist = bvh.ray_cast(o, mathutils.Vector(-n), 2 * fora)
        if hit is None: continue
        h = np.array(hit)
        if abs(h[0]) > 0.875 or h[2] > 1.40: continue          # retrovisor / antena
        if np.dot(np.array(nh), n) < 0.2 and np.dot(-np.array(nh), n) < 0.2: continue
        for ye in (yd, yt):                                     # vão das caixas de roda
            if h[0] > 0.55 and np.hypot(h[1] - ye, h[2] - ze) < rc + 0.03: h = None; break
        if h is None: continue
        T[i] = h
    return T

def laplaciano(nr):
    idx = lambda i, j: i * NP + j; L = []
    for i in range(nr):
        for j in range(NP):
            viz = [(i + a, j + b) for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)) if 0 <= i + a < nr and 0 <= j + b < NP]
            linha = np.zeros(nr * NP); linha[idx(i, j)] = 1
            for a, b in viz: linha[idx(a, b)] -= 1 / len(viz)
            L.append(linha)
    return np.array(L)

def ajustar(iteracoes=6, lam=float(os.environ.get('LAM', '1.0'))):
    """Resolve C = argmin |W·C - T|² + lam²·|L·(C - C0)|²: o Laplaciano preserva a distribuição
    original dos pontos do cage (sem dobras), enquanto o limite encosta na referência."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.environ['SEM_AJUSTE'] = '1'
    bvh = bvh_referencia()
    guia = casca.criar_guia()
    C0 = ler_cage(guia); C = C0.copy(); nr = len(C) // NP
    Wx, Wyz = matriz_W(guia, C)
    Lp = laplaciano(nr)
    livre = C0[:, 0] > 1e-6
    for it in range(iteracoes):
        G = grade(guia); P = amostra(G); N = amostra(normais(G))
        T = alvos(bvh, P, N); ok = ~np.isnan(T[:, 0])
        e = np.linalg.norm(T[ok] - P[ok], axis=1)
        print(f'iter {it}: {ok.sum()}/{len(ok)} alvos, erro médio {e.mean()*1000:.1f} mm, p95 {np.percentile(e,95)*1000:.1f} mm')
        for c, W in ((0, Wx), (1, Wyz), (2, Wyz)):
            A = np.vstack([W[ok], lam * Lp]); b = np.concatenate([T[ok, c], lam * (Lp @ C0[:, c])])
            if c == 0:
                C[:, 0] = 0; C[livre, 0] = np.linalg.lstsq(A[:, livre], b, rcond=None)[0]
            else:
                C[:, c] = np.linalg.lstsq(A, b, rcond=None)[0]
        por_cage(guia, C)
    np.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'cage_ajustado.npy'), C.reshape(nr, NP, 3))
    G = grade(guia); P = amostra(G); T = alvos(bvh, P, amostra(normais(G))); ok = ~np.isnan(T[:, 0])
    e = np.linalg.norm(T[ok] - P[ok], axis=1)
    print(f'final: erro médio {e.mean()*1000:.1f} mm, p95 {np.percentile(e,95)*1000:.1f} mm')

if __name__ == '__main__':
    ajustar(int(os.environ.get('ITER', '6')))
