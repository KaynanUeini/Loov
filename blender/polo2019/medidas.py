# Medidas do VW Polo 2019 (geração VI), em metros, conferidas na malha de referência (.skp).
# Eixos: X = largura (X=0 no centro), Y = comprimento (frente em -Y), Z = altura (pneu toca Z=0).
D = dict(
    comprimento=4.057,
    largura=1.744,           # sem retrovisores (referência: ±0.872)
    altura=1.392,            # teto da referência (sem antena)
    entre_eixos=2.556,
    bitola_dianteira=1.487,
    bitola_traseira=1.487,
    altura_livre=0.130,      # vão livre do assoalho
    pneu_largura=0.215,      # 215/45 R17 (rodas da referência)
    pneu_perfil=0.45,
    aro_pol=17,
    balanco_dianteiro=0.8205,
    balanco_traseiro=0.6805,
)
D['pneu_diametro'] = D['aro_pol'] * 0.0254 + 2 * D['pneu_largura'] * D['pneu_perfil']   # 0.625 m
D['pneu_raio'] = D['pneu_diametro'] / 2
D['y_frente'] = -D['comprimento'] / 2
D['y_traseira'] = D['comprimento'] / 2
D['y_eixo_d'] = D['y_frente'] + D['balanco_dianteiro']     # -1.208
D['y_eixo_t'] = D['y_eixo_d'] + D['entre_eixos']           # 1.348
D['z_eixo'] = D['pneu_raio']
D['raio_caixa'] = D['pneu_raio'] + 0.045   # abertura da caixa de roda
assert abs(D['y_eixo_t'] + D['balanco_traseiro'] - D['y_traseira']) < 1e-6
