#!/usr/bin/env python3
"""
docs/image_search_test_scenarios.md の3シーンに対応するテスト用画像を生成する。

実際のカメラ写真の代わりに、Claude Vision がそれっぽく認識できる程度の
合成画像(PIL製)を出力する。目視確認用・手動テスト用であり、自動テストの
アサーションには使わない。

使い方:
  python3 scripts/generate_image_search_test_photos.py
"""

import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT_DIR = Path(__file__).resolve().parent.parent / "docs" / "image_search_test_photos"


def _font(size: int) -> ImageFont.ImageFont:
    for name in ("Arial.ttf", "Helvetica.ttf", "/System/Library/Fonts/Helvetica.ttc"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def scene1_laptop() -> Image.Image:
    """シーン1: ノートPC1台だけがはっきり写っている写真"""
    img = Image.new("RGB", (800, 600), color=(235, 235, 238))
    draw = ImageDraw.Draw(img)

    # 机
    draw.rectangle([0, 420, 800, 600], fill=(181, 143, 99))

    # ノートPC本体(キーボード側)
    draw.rounded_rectangle([220, 380, 580, 430], radius=6, fill=(60, 62, 66))
    # ノートPC画面
    draw.polygon([(230, 380), (570, 380), (600, 140), (200, 140)], fill=(30, 31, 34))
    draw.polygon([(245, 368), (555, 368), (580, 155), (220, 155)], fill=(20, 110, 170))

    # 画面ハイライト
    draw.line([(260, 200), (520, 200)], fill=(255, 255, 255), width=3)
    draw.line([(260, 230), (480, 230)], fill=(255, 255, 255), width=2)

    img = img.filter(ImageFilter.SMOOTH)
    return img


def scene2_blurry_multi() -> Image.Image:
    """シーン2: ピンボケしていたり、複数の物が写っている写真"""
    img = Image.new("RGB", (800, 600), color=(210, 208, 200))
    draw = ImageDraw.Draw(img)

    random.seed(2)
    shapes = [
        ("rect", (80, 380, 260, 520), (90, 90, 95)),   # プリンタ風
        ("rect", (320, 300, 480, 520), (200, 30, 40)), # 工具箱風(赤)
        ("ellipse", (520, 340, 700, 480), (40, 60, 120)),  # マグ/ボトル風
        ("rect", (140, 200, 300, 340), (70, 130, 90)),  # 別の機材
    ]
    for kind, box, color in shapes:
        if kind == "rect":
            draw.rectangle(box, fill=color)
        else:
            draw.ellipse(box, fill=color)

    for _ in range(120):
        x, y = random.randint(0, 800), random.randint(0, 600)
        r = random.randint(1, 3)
        draw.ellipse([x, y, x + r, y + r], fill=(255, 255, 255, 40))

    img = img.filter(ImageFilter.GaussianBlur(radius=9))
    return img


def scene3_unrelated_landscape() -> Image.Image:
    """シーン3: 業務・マニュアルと関係なさそうな写真(風景)"""
    img = Image.new("RGB", (800, 600), color=(255, 255, 255))
    draw = ImageDraw.Draw(img)

    for y in range(0, 380):
        t = y / 380
        r = int(120 + (200 - 120) * t)
        g = int(170 + (220 - 170) * t)
        b = int(240 + (255 - 240) * t)
        draw.line([(0, y), (800, y)], fill=(r, g, b))

    draw.ellipse([600, 40, 700, 140], fill=(255, 236, 150))

    draw.polygon([(0, 420), (250, 220), (420, 420)], fill=(90, 130, 100))
    draw.polygon([(300, 420), (560, 260), (800, 420)], fill=(70, 110, 85))

    draw.rectangle([0, 400, 800, 600], fill=(160, 190, 130))

    img = img.filter(ImageFilter.SMOOTH_MORE)
    return img


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    scenes = {
        "scene1_laptop_clear.jpg": scene1_laptop(),
        "scene2_blurry_multiple_objects.jpg": scene2_blurry_multi(),
        "scene3_unrelated_landscape.jpg": scene3_unrelated_landscape(),
    }

    for filename, image in scenes.items():
        path = OUT_DIR / filename
        image.convert("RGB").save(path, "JPEG", quality=85)
        print(f"generated: {path.relative_to(OUT_DIR.parent.parent)}")


if __name__ == "__main__":
    main()
