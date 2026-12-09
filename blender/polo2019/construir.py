# Polo 2019 do zero: casca guia -> painéis -> detalhes -> rodas -> estúdio -> renders de auditoria.
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh
import casca, superficie, paineis, materiais, detalhes, rodas, estudio, auditoria

SAIDA = sys.argv[sys.argv.index('--') + 1] if '--' in sys.argv else 'out/final'
os.makedirs(SAIDA, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
guia = casca.criar_guia()
S = superficie.Superficie(guia)
M = materiais.criar()
obs = paineis.construir(S, guia, M)
detalhes.construir(S, guia, M, obs)
rodas.construir(M)
estudio.construir()
# Ctrl+A (escala) em tudo e normais recalculadas para fora via bmesh
for ob in bpy.data.objects:
    if ob.type == 'MESH' and ob.parent is None and tuple(ob.scale) != (1, 1, 1):
        ob.data.transform(__import__('mathutils').Matrix.Diagonal((*ob.scale, 1))); ob.scale = (1, 1, 1)
for nome, ob in obs.items():
    if ob.type == 'MESH' and nome != 'bloqueio_interno':
        bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(ob.data); bm.free()
        if 'uv_grade' in ob:   # painel aberto: confere contra a normal da casca
            import numpy as np
            n, m = ob['grade_nm']; uv = np.array(ob['uv_grade']).reshape(n, m, 2)
            paineis.orientar_para_fora(ob, S, uv)
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(SAIDA, 'polo2019.blend')))
amostras = int(os.environ.get('AMOSTRAS', '64'))
nomes = os.environ.get('VISTAS'); nomes = nomes.split(',') if nomes else None
auditoria.render(SAIDA, nomes=nomes, amostras=amostras)
