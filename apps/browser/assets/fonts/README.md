# Noto Sans JP

Fuente de Google Fonts / Noto, SIL Open Font License 1.1 (ver `OFL.txt`).
Descargada de `google/fonts/ofl/notosansjp/NotoSansJP[wght].ttf` el 31/12/2026.
Se generó una instancia estática de peso 400 con FontTools 4.69.1 para incrustación PDF; no se eliminaron glifos.

Reproducción:

```python
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
font = TTFont("NotoSansJP[wght].ttf")
instantiateVariableFont(font, {"wght": 400}, inplace=True)
font.save("NotoSansJP-Regular.ttf")
```

La licencia y los créditos de la fuente se incluyen en el APK. Los caracteres que esta fuente no cubra causan un error explícito al exportar PDF, en vez de generar cuadrados o perder texto.
