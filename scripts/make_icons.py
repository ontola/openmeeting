"""Makes the app icons for every platform from the in-app mark (seal red
rounded square with the white forum glyph, lib/ui/app.dart).

    python3 scripts/make_icons.py .     (needs Pillow and flutter on PATH)
"""
import os, shutil, sys
from PIL import Image, ImageDraw, ImageFont
R = sys.argv[1]
FONT = os.path.join(os.path.dirname(os.path.realpath(shutil.which('flutter'))), 'cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
SEAL = (0xB2, 0x3A, 0x26, 255)
G = chr(0xf79d)
S = 1024

def glyph(canvas, box, frac):
    # draw white glyph centred in box (x0,y0,size), glyph size = frac*size
    x0, y0, size = box
    fs = int(size * frac)
    f = ImageFont.truetype(FONT, fs)
    d = ImageDraw.Draw(canvas)
    # Centre the glyph's em square, as Flutter's Icon does (textbbox runs
    # from the ink top to the baseline, which put the mark too high).
    d.text((x0 + (size - fs) / 2, y0 + (size - fs) / 2 + fs), G, font=f, fill='white', anchor='ls')

def mark(rounded=True, pad=0.0):
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    p = int(S * pad)
    if rounded:
        d.rounded_rectangle((p, p, S - p - 1, S - p - 1), radius=int((S - 2 * p) * 0.3), fill=SEAL)
    else:
        d.rectangle((0, 0, S, S), fill=SEAL)
    glyph(im, (p, p, S - 2 * p), 0.58)
    return im

def save(im, path, px, opaque=False):
    out = im.resize((px, px), Image.LANCZOS)
    if opaque:
        bg = Image.new('RGB', out.size, (255, 255, 255)); bg.paste(out, mask=out.split()[3]); out = bg
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out.save(path)

rounded = mark(True, 0.06)     # app-style tile with a little margin
square = mark(False)           # full bleed for iOS/maskable
res = os.path.join(R, 'android/app/src/main/res')
for d, px in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
    save(rounded, f'{res}/mipmap-{d}/ic_launcher.png', px)
    # adaptive foreground: 108dp canvas, glyph in 66dp safe zone
    fg = Image.new('RGBA', (S, S), (0, 0, 0, 0)); glyph(fg, (0, 0, S), 0.44)
    save(fg, f'{res}/mipmap-{d}/ic_launcher_foreground.png', int(px * 108 / 48))
    save(rounded, f'{res}/drawable-{d}/launch_mark.png', px * 2)
os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''')
open(f'{res}/values/ic_launcher_background.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#B23A26</color>
</resources>
''')
for v in ('drawable', 'drawable-v21'):
    open(f'{res}/{v}/launch_background.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@android:color/white" />
    <item>
        <bitmap android:gravity="center" android:src="@drawable/launch_mark" />
    </item>
</layer-list>
''')

import json
ios = os.path.join(R, 'ios/Runner/Assets.xcassets/AppIcon.appiconset')
for img in json.load(open(f'{ios}/Contents.json'))['images']:
    px = round(float(img['size'].split('x')[0]) * int(img['scale'][0]))
    save(square, f"{ios}/{img['filename']}", px, opaque=True)
li = os.path.join(R, 'ios/Runner/Assets.xcassets/LaunchImage.imageset')
for n, k in (('LaunchImage.png', 1), ('LaunchImage@2x.png', 2), ('LaunchImage@3x.png', 3)):
    save(rounded, f'{li}/{n}', 96 * k)

mac = os.path.join(R, 'macos/Runner/Assets.xcassets/AppIcon.appiconset')
macmark = mark(True, 0.1)  # macOS icons sit inside a ~80% tile
for px in (16, 32, 64, 128, 256, 512, 1024):
    save(macmark, f'{mac}/app_icon_{px}.png', px)

web = os.path.join(R, 'web')
save(rounded, f'{web}/favicon.png', 32)
save(rounded, f'{web}/icons/Icon-192.png', 192); save(rounded, f'{web}/icons/Icon-512.png', 512)
mask = Image.new('RGBA', (S, S), SEAL); glyph(mask, (0, 0, S), 0.58 * 0.8)
save(mask, f'{web}/icons/Icon-maskable-192.png', 192); save(mask, f'{web}/icons/Icon-maskable-512.png', 512)
rounded.save(os.path.join(R, 'windows/runner/resources/app_icon.ico'), sizes=[(16,16),(24,24),(32,32),(48,48),(64,64),(128,128),(256,256)])
