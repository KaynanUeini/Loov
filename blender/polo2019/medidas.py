# Medidas reais do VW Polo 2019 (geração VI, versão brasileira), em metros.
# Eixos: X = largura (X=0 no centro), Y = comprimento (frente em -Y), Z = altura (pneu toca Z=0).
D = dict(
    comprimento=4.057,
    largura=1.751,           # sem retrovisores
    altura=1.468,
    entre_eixos=2.566,
    bitola_dianteira=1.525,
    bitola_traseira=1.505,
    altura_livre=0.150,      # vão livre do assoalho
    pneu_largura=0.195,      # 195/55 R16
    pneu_perfil=0.55,
    aro_pol=16,
    balanco_dianteiro=0.810,
    balanco_traseiro=0.681,
)
D['pneu_diametro'] = D['aro_pol'] * 0.0254 + 2 * D['pneu_largura'] * D['pneu_perfil']   # 0.621 m
D['pneu_raio'] = D['pneu_diametro'] / 2
D['y_frente'] = -D['comprimento'] / 2
D['y_traseira'] = D['comprimento'] / 2
D['y_eixo_d'] = D['y_frente'] + D['balanco_dianteiro']
D['y_eixo_t'] = D['y_eixo_d'] + D['entre_eixos']
D['z_eixo'] = D['pneu_raio']
D['raio_caixa'] = D['pneu_raio'] + 0.055   # abertura da caixa de roda
assert abs(D['y_eixo_t'] + D['balanco_traseiro'] - D['y_traseira']) < 1e-6
