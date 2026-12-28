"""JPG export for the portfolio set: sRGB, quality 80 (card 85), under 500 KB. Usage: python3 export.py <dir> (holding raw/ and cards/)."""
import io, os, sys
from PIL import Image, ImageCms
d = sys.argv[1] if len(sys.argv) > 1 else 'portfolio'
out = os.path.join(d, 'prometheus'); os.makedirs(out, exist_ok=True)
icc = ImageCms.ImageCmsProfile(ImageCms.createProfile('sRGB')).tobytes()
order = ['today', 'mind', 'plan', 'workout', 'food', 'logs', 'soul', 'won']
files = [(f'raw/{n}.png', f'prometheus-phone-{i + 1}.jpg') for i, n in enumerate(order)]
files += [('cards/card.png', 'prometheus-card.jpg'), ('cards/list.png', 'prometheus-list.jpg'), ('cards/folder.png', 'prometheus-folder.jpg')]
for src, dst in files:
    im, q = Image.open(os.path.join(d, src)).convert('RGB'), 85 if 'card' in dst else 80
    while True:
        b = io.BytesIO(); im.save(b, 'JPEG', quality=q, optimize=True, progressive=True, icc_profile=icc)
        if b.tell() < 500_000 or q <= 60: break
        q -= 5
    open(os.path.join(out, dst), 'wb').write(b.getvalue()); print(dst, im.size, f'q{q}', b.tell() // 1024, 'KB')
