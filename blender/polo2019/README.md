# Polo 2019 (Blender, por script)

Modelo do VW Polo 2019 feito do zero com `bpy`, seguindo o pipeline de modelagem
automotiva (casca guia por seções → painéis com fresta → detalhes → rodas → estúdio).
Sem logo da marca. Placas são fictícias.

## Como gerar

Precisa do Blender 5.3 ou do módulo `bpy` 5.3 (`pip install bpy==5.3.1 scipy pillow`, Python 3.13).

```sh
cd blender/polo2019
# .blend completo + renders de auditoria (lateral, frontal, traseira, topo, 3/4)
AMOSTRAS=64 python construir.py -- saida
# só algumas vistas
AMOSTRAS=24 VISTAS=tres_quartos,frontal python construir.py -- saida
# folha única com as vistas
python folha.py saida saida/auditoria.jpg
# versão leve para o app (frente em +X, como o hatch.glb)
python exportar_glb.py -- ../../public/modelos/polo2019.glb
```

### Carro da rota no app (`public/modelos/hatch.glb`)

O carro que anda na rota da tela "Agendado" sai do modelo final (`carro_ref.py` →
`carro_loov.blend`). Mesma convenção do arquivo antigo: frente em +X, chão em z=0,
centro na origem, Y pra cima no glTF, ~4,1 m de comprimento. Sem interior, pneus e
carroceria decimados (capô, tampa traseira e vidros ficam inteiros), materiais simples.

```sh
RAZAO=0.35 python exportar_glb_loov.py -- carro_loov.blend ../../public/modelos/hatch.glb
```

Com o Blender instalado: `blender -b --python construir.py -- saida`.

## Arquivos

| Arquivo | O que faz |
|---|---|
| `medidas.py` | Medidas reais (m): comprimento, largura, entre-eixos, bitolas, pneu 195/55 R16… |
| `casca.py` | Casca guia (`Guide_Mesh`): lofting de seções transversais, meio carro, Mirror + Subdivision 4 |
| `superficie.py` | Transforma a casca em S(u, v), com mapas inversos por vista e grades Coons |
| `linhas.py` | Linhas dos painéis desenhadas em vista (lateral, frente, traseira, topo) |
| `paineis.py` | Painéis com fresta e a pilha Mirror → Bevel → Solidify (`rim_inner`) → Subdivision → Shrinkwrap |
| `detalhes.py` | Vidros, borrachas, faróis/lanternas, grades com bloqueio, caixas de roda, retrovisores, maçanetas, limpadores, placas, aerofólio, escapamento |
| `rodas.py` | Pneu e aro por Spin 360°, raios por fatia + Array + Weld, disco e pinça |
| `materiais.py` | Materiais PBR (pintura com verniz, vidro fumê, cromo, pneu…) |
| `estudio.py` | Infinity cove, ring light, softbox de topo, rim lights |
| `auditoria.py` | Câmeras ortográficas e 3/4 com 85 mm |
| `mapa_uv.py` | Depuração: desenha as bordas dos painéis no mapa (u, v) |

## Versão colecionável (Cartas Loov)

- `referencia/`: leitura do `.skp` (formato TLV do SketchUp 2021+) e reconstrução da malha de referência; usada só para medir, sem ir para o app.
- `ajuste.py`: ajusta a casca guia à referência por mínimos quadrados (gera `cage_ajustado.npy`).
- `carro_loov.py`: projeta a casca na referência, alisa as chapas, aplica as diferenças (grade em colmeia, sem emblemas, rodas e retrovisores próprios, assinatura de LED) e salva `carro_loov.blend`.
- `render_loov.py`: renders da carta, herói, traseira e ícone da rota (fundo transparente).
- `carro_ref.py`: versão final das cartas, montada direto sobre a malha de referência (superfícies limpas). Remove emblemas, letreiro e antena, troca grade, rodas e retrovisores, e reclassifica materiais (pintura, vidro, faróis, lanternas).
