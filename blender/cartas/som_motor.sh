#!/bin/bash
# Ronco do motor da carta Mítica (F1 "Rigel"): public/cartas/rigel/motor.mp3
#
# Origem: gravação real de F1 na beira da pista, licença CC0 (domínio público:
# pode copiar, modificar e usar comercialmente sem pedir permissão):
#   Freesound 41855 — "f1_07_fuji_corner.wav" (Heigh-hoo), Fuji Speedway 2007
#   https://freesound.org/s/41855/
# Trecho de 5,0 s a 17,5 s: o carro freia, contorna a curva e sai acelerando
# trocando marcha. Mudanças nossas:
#   - tom 10% mais grave (lembra mais um turbo dos anos 80 do que um V8 de 2007);
#   - equalização: mais corpo no grave (140 Hz) e menos agudo áspero (3,5 kHz);
#   - compressor leve;
#   - assobio de turbo sintetizado (sobe e desce junto com a passagem) e um
#     "pssh" de alívio da válvula no fim (ruído rosa filtrado);
#   - entrada e saída suaves e volume padronizado (-16 LUFS).
# Uso: bash blender/cartas/som_motor.sh   (precisa de curl e ffmpeg)
set -e
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
curl -sL -o "$TMP/f1.mp3" https://cdn.freesound.org/previews/41/41855_21830-hq.mp3

INICIO=5.0; D=12.5; TOM=0.9
FIM=$(python3 -c "print($D-1.6)"); PSSH=$(python3 -c "print($D-1.4)"); PSSH_FIM=$(python3 -c "print($D-0.7)")
ffmpeg -v error -y -ss $INICIO -t $D -i "$TMP/f1.mp3" \
  -f lavfi -t $D -i "aevalsrc='0.009*sin(t*PI/$D)*sin(2*PI*(2600*t-900*$D/PI*cos(PI*t/$D)))':s=44100" \
  -f lavfi -t $D -i "anoisesrc=c=pink:a=0.02:r=44100" \
  -filter_complex "
  [0:a]aresample=44100,asetrate=44100*$TOM,aresample=44100,atempo=1/$TOM,highpass=f=45,
       equalizer=f=140:t=q:w=1:g=3,equalizer=f=3500:t=q:w=1.2:g=-2,
       acompressor=threshold=-20dB:ratio=3:attack=10:release=200[motor];
  [2:a]bandpass=f=5500:w=3000,volume='if(gt(t,$PSSH),1.0,0.0)':eval=frame,afade=t=out:st=$PSSH_FIM:d=0.7[pssh];
  [motor][1:a][pssh]amix=inputs=3:weights='1 1 0.5':normalize=0,
       afade=t=in:d=0.25,afade=t=out:st=$FIM:d=1.6,loudnorm=I=-16:TP=-1.5:LRA=11" \
  -ar 44100 -b:a 96k "$RAIZ/public/cartas/rigel/motor.mp3"
echo "gravado public/cartas/rigel/motor.mp3"
