"""Junta as fotos das telas em uma imagem só, com o nome de cada uma, para ver tudo de uma vez no celular.
    python3 ios/folha.py <pasta das fotos> <saída.jpg> [nomes na ordem]
Precisa do Pillow."""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

LARGURA, COLUNAS, MARGEM, NOME = 420, 4, 24, 44

pasta, saida, ordem = Path(sys.argv[1]), sys.argv[2], sys.argv[3:]
fotos = sorted(pasta.glob("*.png"), key=lambda f: (ordem.index(f.stem) if f.stem in ordem else len(ordem), f.stem))
if not fotos:
    sys.exit("Nenhuma foto para juntar")

telas = []
for f in fotos:
    with Image.open(f) as im:
        telas.append((f.stem, im.convert("RGB").resize((LARGURA, round(im.height * LARGURA / im.width)))))
colunas = min(COLUNAS, len(telas))
linhas = -(-len(telas) // colunas)
altura = max(im.height for _, im in telas) + NOME + MARGEM
folha = Image.new("RGB", (colunas * (LARGURA + MARGEM) + MARGEM, linhas * altura + MARGEM), "#d9dce1")
desenho, fonte = ImageDraw.Draw(folha), ImageFont.load_default(26)
for i, (nome, im) in enumerate(telas):
    x, y = MARGEM + i % colunas * (LARGURA + MARGEM), MARGEM + i // colunas * altura
    desenho.text((x, y), nome, "#1c1f24", fonte)
    folha.paste(im, (x, y + NOME))
folha.save(saida, quality=85)
