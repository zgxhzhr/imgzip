# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

# -*- coding: utf-8 -*-
"""生成 ImgZip 图标 icon.ico"""
import os
from PIL import Image, ImageDraw

S = 256
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# 背景：圆角矩形 + 竖向渐变（蓝紫 -> 深蓝）
bg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
bd = ImageDraw.Draw(bg)
for y in range(S):
    t = y / S
    r = int(58 + (24 - 58) * t)
    g = int(122 + (58 - 122) * t)
    b = int(224 + (168 - 224) * t)
    bd.line([(0, y), (S, y)], fill=(r, g, b, 255))
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=56, fill=255)
img.paste(bg, (0, 0), mask)

d = ImageDraw.Draw(img)
# 白色相片框
d.rounded_rectangle([38, 60, 218, 196], radius=18, outline=(255, 255, 255, 255), width=11)
# 相片里的山
d.polygon([(60, 176), (104, 116), (140, 176)], fill=(255, 255, 255, 220))
d.polygon([(118, 176), (160, 128), (198, 176)], fill=(255, 255, 255, 160))
# 右下角压缩箭头（绿色）
d.rounded_rectangle([138, 150, 226, 244], radius=30, fill=(46, 204, 113, 255))
ax, ay = 182, 168
d.polygon([(ax - 17, ay), (ax + 17, ay), (ax, ay + 18)], fill=(255, 255, 255, 255))
d.rectangle([ax - 6, ay + 34, ax + 6, ay + 46], fill=(255, 255, 255, 255))
d.rectangle([ax - 16, ay + 52, ax + 16, ay + 62], fill=(255, 255, 255, 255))

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon.ico")
img.save(out, sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)])
print(out, os.path.getsize(out), "bytes")
