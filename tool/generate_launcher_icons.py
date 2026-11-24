"""Regenerate native launcher artwork with Python 3 and Pillow (not an app dependency)."""
import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "android/app/src/main/res"
CATALOG = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
INK, PAPER, ORANGE = "#191815", "#F8F4EB", "#E8562D"
# Launcher proportions make the same IrisMark legible at home-screen sizes.
CENTER, RING, STROKE = 32, 17, 2.5
ACCENT = (40, 23, 9)
PUPIL = (CENTER, CENTER, 4)


def bitmap(size, legacy=False):
    scale = size * 4 / 64
    def box(x, y, r):
        return tuple(round(v * scale) for v in (x-r, y-r, x+r, y+r))
    side = size * 4
    image = Image.new('RGBA' if legacy else 'RGB', (side, side), (0, 0, 0, 0) if legacy else INK)
    draw = ImageDraw.Draw(image)
    if legacy:
        draw.rounded_rectangle((0, 0, side-1, side-1), radius=round(15*scale), fill=INK)
    draw.ellipse(box(CENTER, CENTER, RING+STROKE/2), fill=PAPER)
    draw.ellipse(box(CENTER, CENTER, RING-STROKE/2), fill=INK)
    draw.ellipse(box(*ACCENT), fill=ORANGE)
    draw.ellipse(box(*PUPIL), fill=PAPER)
    return image.resize((size, size), Image.Resampling.LANCZOS)


def circle(x, y, r):
    return f'M{x-r},{y}a{r},{r} 0,1 0,{2*r},0a{r},{r} 0,1 0,{-2*r},0z'


def vector(monochrome):
    # The 64-unit artwork occupies the central 64dp of the adaptive 108dp layer.
    white = '#FFFFFF'
    name = 'ic_iris_mono' if monochrome else 'ic_iris_foreground'
    body = f'''<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <group android:translateX="22" android:translateY="22">
        <path android:pathData="{circle(CENTER,CENTER,RING)}" android:strokeWidth="{STROKE}" android:strokeColor="{white if monochrome else PAPER}" />
        <path android:pathData="{circle(*ACCENT)}" android:fillColor="{white if monochrome else ORANGE}" />
        <path android:pathData="{circle(*PUPIL)}" android:fillColor="{white if monochrome else PAPER}" />
    </group>
</vector>
'''
    (RES / 'drawable' / f'{name}.xml').write_text(body, encoding='utf-8')


def main():
    for density, size in [('mdpi',48), ('hdpi',72), ('xhdpi',96), ('xxhdpi',144), ('xxxhdpi',192)]:
        bitmap(size, legacy=True).save(RES / f'mipmap-{density}/ic_launcher.png')
    for entry in json.loads((CATALOG / 'Contents.json').read_text())['images']:
        size = round(float(entry['size'].split('x')[0]) * int(entry['scale'][:-1]))
        bitmap(size).save(CATALOG / entry['filename'])
    for mono in (False, True):
        vector(mono)
        folder = RES / ('mipmap-anydpi-v33' if mono else 'mipmap-anydpi-v26')
        folder.mkdir(exist_ok=True)
        extra = '    <monochrome android:drawable="@drawable/ic_iris_mono" />\n' if mono else ''
        (folder / 'ic_launcher.xml').write_text(f'''<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/iris_icon_ink" />
    <foreground android:drawable="@drawable/ic_iris_foreground" />
{extra}</adaptive-icon>
''', encoding='utf-8')
    (RES / 'values/launcher_colors.xml').write_text(f'<resources>\n    <color name="iris_icon_ink">{INK}</color>\n</resources>\n', encoding='utf-8')


if __name__ == '__main__':
    main()
