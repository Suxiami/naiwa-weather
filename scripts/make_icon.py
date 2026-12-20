#!/usr/bin/env python3
"""生成 App 图标 (1024x1024 PNG), 纯标准库实现, CI 里直接跑。
黄色梨形小怪物 + 天空渐变, 和 App 形象呼应。"""
import math
import struct
import sys
import zlib

W = H = 1024


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def inside_ellipse(x, y, cx, cy, rx, ry):
    return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1


def pixel(x, y):
    # 天空渐变: 深蓝 -> 浅蓝
    t = y / H
    r, g, b = lerp((38, 84, 160), (110, 175, 235), t)
    # 太阳光晕
    d = math.hypot(x - 790, y - 220)
    if d < 320:
        glow = max(0.0, 1 - d / 320) ** 2 * 0.55
        r, g, b = lerp((r, g, b), (255, 214, 90), glow)
    if d < 105:
        r, g, b = (255, 205, 70)
    # 云 (底部两朵)
    for cx, cy, rx, ry in [(250, 880, 300, 110), (700, 920, 360, 120), (480, 950, 320, 110)]:
        if inside_ellipse(x, y, cx, cy, rx, ry):
            r, g, b = lerp((r, g, b), (255, 255, 255), 0.88)
    # 梨形身体: 上窄下宽, 用随 y 变化的半径
    cx = 512
    # 梨形: 圆头 + 大身体两个椭圆并集
    in_head = inside_ellipse(x, y, cx, 460, 215, 245)
    in_body = inside_ellipse(x, y, cx, 740, 330, 265)
    if in_head or in_body:
        rx = 325
        if True:
            shade = 1 - 0.18 * abs(x - cx) / rx
            r, g, b = (round(252 * shade), round(198 * shade), round(48 * shade))
            # 白肚皮
            if inside_ellipse(x, y, cx, 720, 215, 190):
                r, g, b = (255, 246, 224)
    # 凸眼 (绿眼珠)
    for ex in (425, 599):
        if math.hypot(x - ex, y - 420) <= 62:
            r, g, b = (96, 196, 120)
        if math.hypot(x - ex, y - 420) <= 34:
            r, g, b = (28, 28, 30)
        if math.hypot(x - ex + 14, y - 404) <= 11:
            r, g, b = (255, 255, 255)
    # 微笑嘴 (弧线)
    d = math.hypot(x - 512, y - 470)
    if 78 <= d <= 92 and y > 490:
        r, g, b = (120, 84, 20)
    return r, g, b


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "AppIcon.png"
    raw = bytearray()
    for y in range(H):
        raw.append(0)
        for x in range(W):
            raw.extend(pixel(x, y))
    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    png += chunk(b"IEND", b"")
    with open(out, "wb") as f:
        f.write(png)
    print(f"icon written: {out} ({len(png)} bytes)")


if __name__ == "__main__":
    main()


# --- 临时诊断（拿到编译错误后删除）：把 xcodebuild 的 error 行转成 GitHub annotation ---
import os as _os
_github_path = _os.environ.get("GITHUB_PATH")
if _github_path:
    _wrap_dir = "/tmp/xcwrap"
    _os.makedirs(_wrap_dir, exist_ok=True)
    with open(_wrap_dir + "/xcodebuild", "w") as _f:
        _f.write("#!/bin/bash\n")
        _f.write('REAL=$(/usr/bin/xcrun -f xcodebuild)\n')
        _f.write('"$REAL" "$@" 2>&1 | tee /tmp/xc.log\n')
        _f.write("CODE=${PIPESTATUS[0]}\n")
        _f.write("grep -E 'error:' /tmp/xc.log | head -30 | while IFS= read -r line; do echo \"::error::$line\"; done\n")
        _f.write("exit $CODE\n")
    _os.chmod(_wrap_dir + "/xcodebuild", 0o755)
    with open(_github_path, "a") as _f:
        _f.write(_wrap_dir + "\n")
