# Sariq taksi, yuqoridan ko'rinish. 4x chizib, kichraytiramiz.
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import numpy as np, sys
S = 4
W, H = 128, 256            # yakuniy o'lcham (px), mashina burni tepada
w, h = W*S, H*S
def rr(d, box, r, **kw): d.rounded_rectangle([int(v) for v in box], radius=int(r), **kw)

# kuzov shakli (maska): oldi va orqasi biroz torayadi
body = Image.new('L', (w, h), 0)
d = ImageDraw.Draw(body)
bx0, bx1, by0, by1 = 22*S, 106*S, 14*S, 242*S
rr(d, (bx0, by0, bx1, by1), 30*S, fill=255)
# yon tomonlarni biroz "beli" bilan
mask = np.array(body).astype(np.float32)/255

# soya
shadow = Image.new('L', (w, h), 0)
ImageDraw.Draw(shadow).rounded_rectangle([bx0-2*S, by0+2*S, bx1+2*S, by1+6*S], radius=32*S, fill=150)
shadow = shadow.filter(ImageFilter.GaussianBlur(7*S))

# kuzov rangi: markazda yorqinroq, chetlarda to'qroq (hajm)
xs = np.linspace(-1, 1, w)[None, :]
ys = np.linspace(0, 1, h)[:, None]
cx = (xs * (w/(bx1-bx0)))  # chetga qarab
shade = np.clip(1 - 0.28*np.clip(np.abs(cx),0,1)**2.2, 0, 1)
base = np.array([255, 196, 0], np.float32)
col = base[None, None, :] * shade[..., None] * np.ones((h, 1, 1))
# yuqori yaltiroq chiziq (o'rtada)
gl = np.exp(-((xs*(w/(bx1-bx0)))**2)/0.02) * 0.25
col = col + 255*gl[..., None]*np.ones((h,1,1))
col = np.clip(col, 0, 255)
img = np.zeros((h, w, 4), np.float32)
img[..., :3] = col
img[..., 3] = mask*255
car = Image.fromarray(img.astype(np.uint8), 'RGBA')
d = ImageDraw.Draw(car)

glass = (34, 42, 52, 255)
glass_hi = (70, 86, 102, 255)
# kapot chizig'i
d.line([(40*S, 58*S), (64*S, 52*S), (88*S, 58*S)], fill=(214, 160, 0, 255), width=2*S)
# old oyna (trapetsiya)
d.polygon([(32*S, 76*S), (64*S, 68*S), (96*S, 76*S), (90*S, 104*S), (64*S, 100*S), (38*S, 104*S)], fill=glass)
d.polygon([(40*S, 78*S), (64*S, 72*S), (80*S, 75*S), (50*S, 96*S), (42*S, 98*S)], fill=glass_hi)
# yon oynalar
d.polygon([(30*S, 108*S), (37*S, 108*S), (37*S, 176*S), (30*S, 182*S)], fill=glass)
d.polygon([(98*S, 108*S), (91*S, 108*S), (91*S, 176*S), (98*S, 182*S)], fill=glass)
# tom
rr(d, (39*S, 106*S, 89*S, 182*S), 10*S, fill=(255, 205, 30, 255))
# orqa oyna
d.polygon([(36*S, 186*S), (64*S, 183*S), (92*S, 186*S), (96*S, 206*S), (64*S, 210*S), (32*S, 206*S)], fill=glass)
# taksi shashkasi (tomda): oq-qora katakcha
sx0, sy0, cw = 46*S, 134*S, 6*S
rr(d, (sx0-2*S, sy0-2*S, sx0+6*cw+2*S, sy0+2*cw+2*S), 3*S, fill=(30, 30, 30, 255))
for i in range(6):
    for j in range(2):
        c = (255, 255, 255, 255) if (i+j) % 2 == 0 else (25, 25, 25, 255)
        d.rectangle([sx0+i*cw, sy0+j*cw, sx0+(i+1)*cw-1, sy0+(j+1)*cw-1], fill=c)
# faralar
d.ellipse([28*S, 16*S, 46*S, 26*S], fill=(255, 250, 225, 255))
d.ellipse([82*S, 16*S, 100*S, 26*S], fill=(255, 250, 225, 255))
# stop-chiroqlar
rr(d, (27*S, 232*S, 45*S, 239*S), 3*S, fill=(220, 30, 40, 255))
rr(d, (83*S, 232*S, 101*S, 239*S), 3*S, fill=(220, 30, 40, 255))
# kuzov maskasiga qirqish
car.putalpha(ImageChops.multiply(car.getchannel('A'), body))
# ko'zgular (kuzovdan tashqarida)
d2 = ImageDraw.Draw(car)
rr(d2, (14*S, 92*S, 25*S, 102*S), 4*S, fill=(240, 180, 0, 255))
rr(d2, (103*S, 92*S, 114*S, 102*S), 4*S, fill=(240, 180, 0, 255))
# kuzov chegarasi
edge = body.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.MaxFilter(3))

out = Image.new('RGBA', (w, h), (0, 0, 0, 0))
sh = Image.new('RGBA', (w, h), (0, 0, 0, 255)); sh.putalpha(shadow)
out = Image.alpha_composite(out, sh)
out = Image.alpha_composite(out, car)
ed = Image.new('RGBA', (w, h), (150, 105, 0, 255)); ed.putalpha(ImageChops.multiply(edge, Image.new('L',(w,h),120)))
out = Image.alpha_composite(out, ed)
out = out.resize((W, H), Image.LANCZOS)
out.save(sys.argv[1])
