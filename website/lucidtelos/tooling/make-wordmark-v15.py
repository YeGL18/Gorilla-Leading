"""Size a single vector word mask for the existing Manrope wordmark.

The source font is bundled under the SIL Open Font License (assets/licenses/).
No screenshot or raster image is used.
"""
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.transformPen import TransformPen

ROOT = Path(__file__).resolve().parents[1]
font = instantiateVariableFont(TTFont(ROOT / 'assets/fonts/manrope-variable.ttf'), {'wght': 750})
glyphs = font.getGlyphSet()
cmap = font.getBestCmap()
size = 128
tracking_em = -.02
tracking = size * tracking_em
scale = size / font['head'].unitsPerEm
bounds = []
x = 0
for letter in 'Gorilla':
    glyph = glyphs[cmap[ord(letter)]]
    transform = (scale, 0, 0, -scale, x, 0)
    box = BoundsPen(glyphs)
    glyph.draw(TransformPen(box, transform))
    bounds.append(box.bounds)
    x += glyph.width * scale + tracking

left = min(b[0] for b in bounds)
top = min(b[1] for b in bounds)
right = max(b[2] for b in bounds)
bottom = max(b[3] for b in bounds)
pad = 2
width, height = right-left+pad*2, bottom-top+pad*2
band = width * .9
svg = f'''<svg class="closing-wordmark" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width:.4f} {height:.4f}" width="{width:.4f}" height="{height:.4f}" style="--wordmark-width:{width/size:.6f}" aria-hidden="true" focusable="false" data-sheen-width="{width:.4f}" data-sheen-bandwidth="{band:.4f}">
  <defs>
    <text id="gorilla-word-shape-v15" x="{pad-left:.4f}" y="{pad-top:.4f}" font-size="128" font-weight="750" letter-spacing="{tracking:.4f}" style="font-family:inherit">Gorilla</text>
    <mask id="gorilla-word-mask-v15" maskUnits="userSpaceOnUse" x="0" y="0" width="{width:.4f}" height="{height:.4f}" style="mask-type:alpha"><use href="#gorilla-word-shape-v15" fill="white"/></mask>
    <linearGradient id="gorilla-word-light-v15" data-sheen-gradient="" gradientUnits="userSpaceOnUse" x1="{-band/2:.4f}" y1="{height:.4f}" x2="{band/2:.4f}" y2="0" gradientTransform="translate({-band:.4f} 0)">
      <stop offset="0" stop-color="#effff5" stop-opacity="0"/>
      <stop offset=".12" stop-color="#effff5" stop-opacity=".02"/>
      <stop offset=".26" stop-color="#effff5" stop-opacity=".12"/>
      <stop offset=".4" stop-color="#effff5" stop-opacity=".42"/>
      <stop offset=".5" stop-color="#effff5" stop-opacity=".7"/>
      <stop offset=".6" stop-color="#effff5" stop-opacity=".42"/>
      <stop offset=".74" stop-color="#effff5" stop-opacity=".12"/>
      <stop offset=".88" stop-color="#effff5" stop-opacity=".02"/>
      <stop offset="1" stop-color="#effff5" stop-opacity="0"/>
    </linearGradient>
  </defs>
  <use href="#gorilla-word-shape-v15" fill="#42604b"/>
  <g mask="url(#gorilla-word-mask-v15)"><rect data-sheen-band="" width="{width:.4f}" height="{height:.4f}" fill="url(#gorilla-word-light-v15)" opacity="0"/></g>
</svg>'''
(ROOT/'assets/gorilla-wordmark-v15.svg').write_text(svg+'\n')
print(f'Sized existing Manrope 750 wordmark mask: {width:.2f} × {height:.2f}; band {band:.2f}.')
