# Vesper (esportivo, base 911 Carrera 2012 / 991)

Carro colecionável das Cartas Loov. Montado sobre a malha de referência do `.skp`
(3D Warehouse, usada só como base de medida e superfície) com diferenças no estilo
"GTA": dá pra reconhecer, mas não é igual.

Diferenças em relação ao original:

- sem brasão no capô, sem logo nas rodas e sem letreiro na traseira
- rodas próprias de 7 raios largos, calota lisa, pinças grafite
- retrovisores próprios (concha arredondada)
- entradas de ar dianteiras e grade do motor em colmeia
- faróis e lanternas quase iguais (pra continuar reconhecível)

Medidas reais (m): comprimento 4,491 · largura 1,808 (1,97 com retrovisores) ·
altura 1,292 · entre-eixos 2,450 · pneus 235/40 R19 (d) e 285/35 R19 (t).

## Como gerar

Precisa do módulo `bpy` 5.3 (`pip install bpy==5.3.1 scipy pillow`, Python 3.13) e
reaproveita os módulos de `../polo2019` (materiais, rodas, estúdio, retrovisores).

```sh
# 1) referência: descompacta o .skp (é um zip com model.dat) e monta referencia.blend
#    (malha_911.py usa skp.py / tlv.py de ../polo2019/referencia, com o caminho do model.dat)
python referencia/malha_911.py
# 2) carro com as diferenças + estúdio -> saida/carro_loov.blend
REF911=referencia.blend python carro_911.py -- saida
# 3) auditoria: 3/4 dianteiro (85 mm), 3/4 traseiro, lateral, frente e traseira
AMOSTRAS=16 python auditoria_911.py -- saida
# 4) giro da carta (49 ângulos por cor) e imagens da carta
SEM_POP=1 CORES=amarelo,prata,preto GIROS=$(seq -s, -24 24) python ../polo2019/render_pop.py -- saida
python ../folha_giro.py saida/giro ../../public/cartas/vesper
# 5) modelo leve da rota (public/modelos/esportivo.glb)
RAZAO=0.35 python ../polo2019/exportar_glb_loov.py -- saida/carro_loov.blend ../../public/modelos/esportivo.glb
```

O material do `.skp` fica nos grupos (tag 0x7d1 da instância), não nas faces:
`malha_911.py` herda o material do grupo mais próximo e troca o eixo (o comprimento
vem em X no arquivo; aqui fica em Y, frente em -Y, chão em z=0).
