# Desenho das linhas de painel do Polo (meio carro, X >= 0), em vistas.
# Cada painel é uma grade Coons limitada por 4 linhas: B (baixo), T (topo), L e R (de B para T).
import math
from medidas import D

Yd, Yt, zc, Ra = D['y_eixo_d'], D['y_eixo_t'], D['z_eixo'], D['raio_caixa']

def arco(Y, ang_ini, ang_fim, passo=12, r=Ra):
    """Pontos da caixa de roda na vista lateral. Ângulo 0 = para trás (+Y), 90 = para cima, 180 = para frente."""
    n = max(2, int(abs(ang_fim - ang_ini) / passo) + 1)
    return [('s', Y + r * math.cos(math.radians(a)), zc + r * math.sin(math.radians(a)))
            for a in [ang_ini + (ang_fim - ang_ini) * i / (n - 1) for i in range(n)]]

def ang_z(z, frente):
    """Ângulo em que o arco cruza a altura z (lado da frente ou de trás da caixa)."""
    a = math.degrees(math.asin((z - zc) / Ra))
    return 180 - a if frente else a

SOLEIRA = 0.245
# linhas de porta (vista lateral)
D1 = [('s', -0.83, SOLEIRA), ('s', -0.805, 0.60), ('iso', -0.785, 7)]                 # frente da porta dianteira
D2 = [('s', 0.17, SOLEIRA), ('s', 0.17, 0.60), ('iso', 0.175, 7)]                     # entre portas (coluna B)
D3 = [('s', 0.92, SOLEIRA)] + arco(Yt, 172, 128, passo=11, r=Ra + 0.065) + [('s', 1.13, 0.80), ('iso', 1.165, 7)]  # traseira da porta traseira
# linha do capô (topo do para-lama) e frente do capô
CAPO_LADO = [('iso', y, 7.8) for y in (-1.72, -1.5, -1.25, -1.0, -0.80)]
CAPO_FRENTE = [('f', 0, 0.832), ('f', 0.30, 0.838), ('f', 0.55, 0.848), ('iso', -1.72, 7.8)]
CAPO_TRAS = [('iso', -0.775, 11), ('iso', -0.79, 10), ('iso', -0.80, 7.8)]
# para-brisa
PB_BASE = [('iso', -0.715, 11), ('iso', -0.73, 10), ('iso', -0.745, 9.4)]
PB_TOPO = [('iso', 0.075, 11), ('iso', 0.045, 10), ('iso', 0.02, 9.4)]
PB_LADO = [('iso', y, 9.4) for y in (-0.745, -0.45, -0.2, 0.02)]
# traseira (vista de trás)
TAMPA_LADO = [('r', 0.615, 0.60), ('r', 0.635, 0.80), ('r', 0.625, 0.95), ('r', 0.595, 1.07)]
TAMPA_LADO_SUP = [('r', 0.595, 1.07), ('r', 0.55, 1.20), ('r', 0.45, 1.322)]
TETO_TRAS = [('r', 0, 1.36), ('r', 0.30, 1.345), ('r', 0.45, 1.322)]
PCT_TOPO = [('r', 0, 0.59), ('r', 0.40, 0.592), ('r', 0.615, 0.60), ('s', 1.88, 0.585)] + arco(Yt, 18, 35, passo=8)[::-1]
CINTURA = [('iso', y, 7) for y in (-0.785, -0.5, -0.2, 0.175, 0.5, 0.8, 1.165, 1.45, 1.70)] + [('r', 0.595, 1.07)]

def fatia(lst, y0, y1):
    return [a for a in lst if y0 - 1e-6 <= a[1] <= y1 + 1e-6]

# Painéis: nome -> dict(B, T, L, R, n, m, folga (B,T,L,R), material, espelho_centro)
af_d = ang_z(0.225, True)      # pé dianteiro da caixa dianteira (na borda de baixo)
PAINEIS = {
    'capo': dict(
        B=CAPO_FRENTE, T=CAPO_TRAS,
        L=[('f', 0, 0.832), ('uv', 0, 1), ('iso', -0.775, 11)], R=CAPO_LADO,
        n=18, m=24, folga=(1, 1, 0, 1), mat='pintura'),
    'para_lama': dict(
        B=arco(Yd, 140, -10.3) + [('s', -0.83, SOLEIRA)],
        T=CAPO_LADO,
        L=arco(Yd, 140, 140) [:1] + [('s', -1.57, 0.66), ('s', -1.70, 0.83), ('iso', -1.72, 7.8)],
        R=D1 + [('iso', -0.80, 7.8)],
        n=26, m=12, folga=(1, 1, 1, 1), mat='pintura'),
    'para_choque_d': dict(
        B=[('uv', 0, 2 / 11), ('iso', -1.80, 2), ('iso', -1.65, 2)] + arco(Yd, ang_z(0.235, True), ang_z(0.235, True)),
        T=[('f', 0, 0.832), ('f', 0.30, 0.838), ('f', 0.55, 0.848), ('s', -1.70, 0.83), ('s', -1.57, 0.66)] + arco(Yd, 140, 140),
        L=[('uv', 0, 2 / 11), ('f', 0, 0.40), ('f', 0, 0.832)],
        R=arco(Yd, ang_z(0.235, True), 140),
        n=28, m=14, folga=(0, 1, 0, 1), mat='pintura'),
    'porta_d': dict(
        B=[('s', -0.83, SOLEIRA), ('s', 0.17, SOLEIRA)], T=fatia(CINTURA, -0.785, 0.175),
        L=D1, R=D2, n=18, m=14, folga=(1, 1, 1, 1), mat='pintura'),
    'porta_t': dict(
        B=[('s', 0.17, SOLEIRA), ('s', 0.92, SOLEIRA)], T=fatia(CINTURA, 0.175, 1.165),
        L=D2, R=D3, n=16, m=14, folga=(1, 1, 1, 1), mat='pintura'),
    'lateral_traseira': dict(
        B=[('s', 0.92, SOLEIRA)] + arco(Yt, ang_z(SOLEIRA, True), 35) + [('s', 1.88, 0.585), ('r', 0.615, 0.60)],
        T=fatia(CINTURA, 1.165, 1.70) + [('r', 0.595, 1.07)],
        L=D3, R=TAMPA_LADO,
        n=26, m=14, folga=(1, 0, 1, 1), mat='pintura'),
    'lateral_superior': dict(   # colunas A, B, C e calha do teto (as janelas são recortadas)
        B=CINTURA, T=PB_LADO + [('iso', 0.5, 9.4), ('iso', 1.0, 9.4), ('iso', 1.45, 9.4), ('r', 0.45, 1.322)],
        L=[('iso', -0.785, 7), ('iso', -0.80, 7.8), ('iso', -0.745, 9.4)], R=TAMPA_LADO_SUP,
        n=40, m=8, folga=(1, 1, 1, 1), mat='pintura'),
    'teto': dict(
        B=PB_TOPO, T=TETO_TRAS,
        L=[('iso', 0.075, 11), ('iso', 0.8, 11), ('iso', 1.5, 11), ('uv', 1, 1), ('r', 0, 1.36)],
        R=[('iso', y, 9.4) for y in (0.02, 0.5, 1.0, 1.45)] + [('r', 0.45, 1.322)],
        n=10, m=24, folga=(1, 1, 0, 1), mat='pintura'),
    'para_brisa': dict(
        B=PB_BASE, T=PB_TOPO, L=[('iso', -0.715, 11), ('iso', -0.3, 11), ('iso', 0.075, 11)], R=PB_LADO,
        n=10, m=14, folga=(0, 0, 0, 0), mat='vidro'),
    'grelha_capo': dict(  # churrasqueira (plástico entre capô e para-brisa)
        B=[('iso', -0.775, 11), ('iso', -0.79, 10), ('iso', -0.80, 7.8)],
        T=[('iso', -0.715, 11), ('iso', -0.73, 10), ('iso', -0.745, 9.4)],
        L=[('iso', -0.775, 11), ('iso', -0.715, 11)], R=[('iso', -0.80, 7.8), ('iso', -0.745, 9.4)],
        n=10, m=3, folga=(1, 0, 0, 1), mat='plastico'),
    'tampa_traseira': dict(  # o vidro traseiro é recortado dela
        B=[('r', 0, 0.59), ('r', 0.40, 0.592), ('r', 0.615, 0.60)], T=TETO_TRAS,
        L=[('r', 0, 0.59), ('r', 0, 1.0), ('r', 0, 1.36)], R=TAMPA_LADO + TAMPA_LADO_SUP[1:],
        n=14, m=18, folga=(1, 1, 0, 1), mat='pintura'),
    'para_choque_t': dict(
        B=arco(Yt, ang_z(0.30, False), ang_z(0.30, False)) + [('iso', 1.75, 2), ('uv', 1, 2 / 11)],
        T=arco(Yt, 35, 35) + [('s', 1.88, 0.585), ('r', 0.615, 0.60), ('r', 0.40, 0.592), ('r', 0, 0.59)],
        L=arco(Yt, ang_z(0.30, False), 35), R=[('uv', 1, 2 / 11), ('r', 0, 0.40), ('r', 0, 0.59)],
        n=22, m=12, folga=(0, 1, 1, 0), mat='pintura'),
    'saia': dict(
        B=[('iso', -0.86, 2), ('iso', 0.0, 2), ('iso', 0.98, 2)], T=[('s', -0.859, SOLEIRA), ('s', 0.0, SOLEIRA), ('s', 0.988, SOLEIRA)],
        L=[('iso', -0.86, 2), ('s', -0.859, SOLEIRA)], R=[('iso', 0.98, 2), ('s', 0.988, SOLEIRA)],
        n=24, m=3, folga=(0, 1, 1, 1), mat='pintura'),
}
