# Constrói os painéis a partir da casca guia: grade Coons -> malha de quads com folgas,
# e a pilha de modificadores pedida (Mirror, Bevel por peso, Solidify só borda, Subdivision, Shrinkwrap).
import bpy, bmesh
import numpy as np
from superficie import coons
from linhas import PAINEIS

FOLGA = 0.0045   # fresta total entre painéis (~4,5 mm): cada lado recua metade

def linha_uv(S, ancoras, n):
    """Linha sobre a superfície com n pontos igualmente espaçados (comprimento 3D)."""
    d = S.curva(ancoras, 240)
    p = S.P(d[:, 0], d[:, 1]); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    t = np.linspace(0, L[-1], n)
    return np.stack([np.interp(t, L, d[:, 0]), np.interp(t, L, d[:, 1])], 1)

def grade_painel(S, spec):
    n, m = spec['n'], spec['m']
    B = linha_uv(S, spec['B'], n); T = linha_uv(S, spec['T'], n)
    L = linha_uv(S, spec['L'], m); R = linha_uv(S, spec['R'], m)
    # cantos coincidentes
    L[0] = B[0]; R[0] = B[-1]; L[-1] = T[0]; R[-1] = T[-1]
    return coons(B, T, L, R)   # (n, m, 2)

def aplicar_folga(P3, folga_lados):
    """Recua as bordas marcadas como fresta, ao longo da superfície (direção da linha vizinha)."""
    P = P3.copy(); h = FOLGA / 2
    fb, ft, fl, fr = folga_lados
    def recua(idx, viz, on):
        if not on: return
        d = P3[viz] - P3[idx]; ln = np.linalg.norm(d, axis=-1, keepdims=True); ln[ln == 0] = 1
        P[idx] += d / ln * h
    n, m = P.shape[:2]
    recua((slice(None), 0), (slice(None), 1), fb)
    recua((slice(None), m - 1), (slice(None), m - 2), ft)
    recua((0, slice(None)), (1, slice(None)), fl)
    recua((n - 1, slice(None)), (n - 2, slice(None)), fr)
    return P

def malha_grade(nome, P, uvs=None, centro_x=False):
    """Cria objeto de quads a partir de uma grade (n, m, 3). Normais para fora."""
    n, m = P.shape[:2]
    me = bpy.data.meshes.new(nome); bm = bmesh.new()
    vs = [[bm.verts.new(P[i, j]) for j in range(m)] for i in range(n)]
    for i in range(n - 1):
        for j in range(m - 1):
            bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(nome, me); bpy.context.scene.collection.objects.link(ob)
    for p in me.polygons: p.use_smooth = True
    return ob

def orientar_para_fora(ob, S, uv):
    """Garante normais apontando para fora comparando com a normal da casca."""
    me = ob.data
    if not len(me.polygons): return
    p = me.polygons[len(me.polygons) // 2]
    n_ref = S.Nrm(*uv[uv.shape[0] // 2, uv.shape[1] // 2])
    if np.dot(np.array(p.normal), n_ref) < 0:
        bm = bmesh.new(); bm.from_mesh(me)
        for f in bm.faces: f.normal_flip()
        bm.to_mesh(me); bm.free()

def pilha_modificadores(ob, guia, espessura=0.006, sub=2):
    ob.vertex_groups.new(name='rim_inner')
    m = ob.modifiers.new('Mirror', 'MIRROR'); m.use_axis = (True, False, False); m.use_clip = True; m.use_mirror_merge = True; m.merge_threshold = 0.0008
    b = ob.modifiers.new('Bevel', 'BEVEL'); b.limit_method = 'WEIGHT'; b.segments = 2; b.profile = 1.0; b.width = 0.003
    s = ob.modifiers.new('Solidify', 'SOLIDIFY'); s.thickness = espessura; s.offset = -1; s.use_rim_only = True
    s.shell_vertex_group = 'rim_inner'; s.use_even_offset = True
    d = ob.modifiers.new('Subdivision', 'SUBSURF'); d.levels = sub; d.render_levels = sub
    w = ob.modifiers.new('Shrinkwrap', 'SHRINKWRAP'); w.target = guia; w.wrap_method = 'NEAREST_SURFACEPOINT'
    w.wrap_mode = 'ON_SURFACE'; w.vertex_group = 'rim_inner'; w.invert_vertex_group = True

def construir(S, guia, mats, so=None):
    obs = {}
    for nome, spec in PAINEIS.items():
        if so and nome not in so: continue
        uv = grade_painel(S, spec)
        P3 = S.P(uv[..., 0], uv[..., 1])
        P3 = aplicar_folga(P3, spec['folga'])
        # bordas no plano de simetria exatamente em x = 0
        P3[..., 0][P3[..., 0] < 0.0015] = 0.0
        ob = malha_grade(nome, P3)
        orientar_para_fora(ob, S, uv)
        ob.data.materials.append(mats[spec['mat']])
        if spec['mat'] != 'vidro':
            pilha_modificadores(ob, guia)
        ob['uv_grade'] = uv.reshape(-1).tolist(); ob['grade_nm'] = [spec['n'], spec['m']]
        obs[nome] = ob
    return obs
