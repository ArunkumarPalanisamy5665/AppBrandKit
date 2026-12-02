#!/usr/bin/env python3
"""Unified build-time generator for dynamic_app_icon, dynamic_app_name, dynamic_packagename."""

import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path

try:
    from PIL import Image
    HAS_PIL = True
except ImportError:
    HAS_PIL = False

ALL_PLATFORMS = ["android", "ios", "web", "macos", "windows", "linux"]

IOS_APP_ICONS = [
    ("Icon-App-20x20@1x.png", 20),
    ("Icon-App-20x20@2x.png", 40),
    ("Icon-App-20x20@3x.png", 60),
    ("Icon-App-29x29@1x.png", 29),
    ("Icon-App-29x29@2x.png", 58),
    ("Icon-App-29x29@3x.png", 87),
    ("Icon-App-40x40@1x.png", 40),
    ("Icon-App-40x40@2x.png", 80),
    ("Icon-App-40x40@3x.png", 120),
    ("Icon-App-60x60@2x.png", 120),
    ("Icon-App-60x60@3x.png", 180),
    ("Icon-App-76x76@1x.png", 76),
    ("Icon-App-76x76@2x.png", 152),
    ("Icon-App-83.5x83.5@2x.png", 167),
    ("Icon-App-1024x1024@1x.png", 1024),
]

IOS_LAUNCH_IMAGES = [
    ("LaunchImage.png", 168),
    ("LaunchImage@2x.png", 336),
    ("LaunchImage@3x.png", 504),
]

ANDROID_MIPMAPS = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

ANDROID_ADAPTIVE_MIPMAPS = {
    "mipmap-mdpi": 108,
    "mipmap-hdpi": 162,
    "mipmap-xhdpi": 216,
    "mipmap-xxhdpi": 324,
    "mipmap-xxxhdpi": 432,
}

MACOS_ICONS = [
    ("app_icon_16.png", 16),
    ("app_icon_32.png", 32),
    ("app_icon_64.png", 64),
    ("app_icon_128.png", 128),
    ("app_icon_256.png", 256),
    ("app_icon_512.png", 512),
    ("app_icon_1024.png", 1024),
]


DEFAULT_ADAPTIVE_SCALE = 0.62
WEB_MASKABLE_SCALE = 0.80
_WARNED_NO_PIL = False


def parse_hex_color(hex_str: str) -> tuple[int, int, int]:
    cleaned = hex_str.strip().lstrip("#")
    if len(cleaned) == 3:
        cleaned = "".join(c * 2 for c in cleaned)
    if len(cleaned) != 6:
        return (255, 255, 255)
    return tuple(int(cleaned[i:i + 2], 16) for i in (0, 2, 4))


def hex_no_hash(hex_str: str) -> str:
    r, g, b = parse_hex_color(hex_str)
    return f"{r:02X}{g:02X}{b:02X}"


def has_meaningful_alpha(src: Path) -> bool:
    if not HAS_PIL:
        return False
    with Image.open(src) as img:
        rgba = img.convert("RGBA")
        min_a, max_a = rgba.getchannel("A").getextrema()
        return min_a < 250 and max_a > 0


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def _decode_png_rgba(png_bytes: bytes) -> tuple[int, int, list[bytearray]]:
    pos = 8
    idat = bytearray()
    w = h = bd = ct = 0
    while pos < len(png_bytes):
        length = struct.unpack(">I", png_bytes[pos:pos + 4])[0]
        tag = png_bytes[pos + 4:pos + 8]
        chunk_data = png_bytes[pos + 8:pos + 8 + length]
        if tag == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", chunk_data[:10])
        elif tag == b"IDAT":
            idat.extend(chunk_data)
        elif tag == b"IEND":
            break
        pos += 12 + length
    if bd != 8 or ct not in (2, 6):
        raise ValueError(f"Unsupported PNG format (bit_depth={bd}, color_type={ct})")
    bpp = 3 if ct == 2 else 4
    stride = w * bpp
    raw = zlib.decompress(bytes(idat))
    prev = bytearray(stride)
    rows: list[bytearray] = []
    idx = 0
    for _ in range(h):
        ftype = raw[idx]
        idx += 1
        scan = bytearray(raw[idx:idx + stride])
        idx += stride
        if ftype == 1:
            for i in range(bpp, stride):
                scan[i] = (scan[i] + scan[i - bpp]) & 0xFF
        elif ftype == 2:
            for i in range(stride):
                scan[i] = (scan[i] + prev[i]) & 0xFF
        elif ftype == 3:
            for i in range(stride):
                a = scan[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:
            for i in range(stride):
                a = scan[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                scan[i] = (scan[i] + _paeth(a, b, c)) & 0xFF
        prev = scan
        if bpp == 4:
            rows.append(scan)
        else:
            rgba_row = bytearray(w * 4)
            for x in range(w):
                rgba_row[x * 4] = scan[x * 3]
                rgba_row[x * 4 + 1] = scan[x * 3 + 1]
                rgba_row[x * 4 + 2] = scan[x * 3 + 2]
                rgba_row[x * 4 + 3] = 255
            rows.append(rgba_row)
    return w, h, rows


def _encode_png_rgba(w: int, h: int, rows: list[bytearray]) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = bytearray()
    for row in rows:
        raw.append(0)
        raw.extend(row)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b"")


def sample_corner_bg_hex(src: Path, fallback: str = "#FFFFFF") -> str:
    if HAS_PIL:
        with Image.open(src) as img:
            rgba = img.convert("RGBA")
            r, g, b, a = rgba.getpixel((0, 0))
            if a >= 250:
                return f"#{r:02X}{g:02X}{b:02X}"
        return fallback
    if sys.platform == "darwin":
        try:
            with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
                tmp_png = Path(tf.name)
            try:
                subprocess.run(["sips", "-s", "format", "png", "-z", "16", "16", str(src), "--out", str(tmp_png)], check=True, capture_output=True)
                _, _, rows = _decode_png_rgba(tmp_png.read_bytes())
                r, g, b, a = rows[0][0], rows[0][1], rows[0][2], rows[0][3]
                if a >= 250:
                    return f"#{r:02X}{g:02X}{b:02X}"
            finally:
                tmp_png.unlink(missing_ok=True)
        except Exception:
            pass
    return fallback


def resize_image(src: Path, dest: Path, size: int, remove_alpha: bool = False, bg_hex: str = "#FFFFFF"):
    dest.parent.mkdir(parents=True, exist_ok=True)
    if HAS_PIL:
        with Image.open(src) as img:
            if remove_alpha:
                rgba = img.convert("RGBA")
                bg = Image.new("RGB", rgba.size, parse_hex_color(bg_hex))
                bg.paste(rgba, mask=rgba.split()[3])
                out = bg.resize((size, size), Image.Resampling.LANCZOS)
            else:
                out = img.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
            out.save(dest, format="PNG")
        return

    if sys.platform == "darwin":
        if remove_alpha:
            # Convert through JPEG in temp file to strip alpha channel cleanly via sips
            with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as tf:
                tmp_jpg = Path(tf.name)
            try:
                subprocess.run(
                    ["sips", "-s", "format", "jpeg", "-z", str(size), str(size), str(src), "--out", str(tmp_jpg)],
                    check=True, capture_output=True, text=True,
                )
                subprocess.run(
                    ["sips", "-s", "format", "png", str(tmp_jpg), "--out", str(dest)],
                    check=True, capture_output=True, text=True,
                )
            finally:
                tmp_jpg.unlink(missing_ok=True)
        else:
            subprocess.run(
                ["sips", "-s", "format", "png", "-z", str(size), str(size), str(src), "--out", str(dest)],
                check=True, capture_output=True, text=True,
            )
        return

    raise RuntimeError("Pillow (PIL) is required on non-macOS systems: pip install pillow")


def resize_padded_image(
    src: Path,
    dest: Path,
    size: int,
    scale: float = 1.0,
    remove_alpha: bool = False,
    bg_hex: str = "#FFFFFF",
):
    scale = max(0.2, min(1.0, float(scale)))
    if scale >= 0.99:
        resize_image(src, dest, size, remove_alpha=remove_alpha, bg_hex=bg_hex)
        return

    dest.parent.mkdir(parents=True, exist_ok=True)
    inner = max(1, int(round(size * scale)))
    offset = (size - inner) // 2

    if HAS_PIL:
        with Image.open(src) as img:
            rgba = img.convert("RGBA").resize((inner, inner), Image.Resampling.LANCZOS)
            if remove_alpha:
                canvas = Image.new("RGB", (size, size), parse_hex_color(bg_hex))
                canvas.paste(rgba, (offset, offset), mask=rgba.split()[3])
            else:
                canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
                canvas.paste(rgba, (offset, offset), mask=rgba.split()[3])
            canvas.save(dest, format="PNG")
        return

    if sys.platform == "darwin":
        if remove_alpha:
            with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as tf1, \
                 tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as tf2:
                tmp_inner = Path(tf1.name)
                tmp_padded = Path(tf2.name)
            try:
                subprocess.run(
                    ["sips", "-s", "format", "jpeg", "-z", str(inner), str(inner), str(src), "--out", str(tmp_inner)],
                    check=True, capture_output=True, text=True,
                )
                subprocess.run(
                    ["sips", "-p", str(size), str(size), "--padColor", hex_no_hash(bg_hex), str(tmp_inner), "--out", str(tmp_padded)],
                    check=True, capture_output=True, text=True,
                )
                subprocess.run(
                    ["sips", "-s", "format", "png", str(tmp_padded), "--out", str(dest)],
                    check=True, capture_output=True, text=True,
                )
            finally:
                tmp_inner.unlink(missing_ok=True)
                tmp_padded.unlink(missing_ok=True)
            return

        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            tmp_inner_png = Path(tf.name)
        try:
            subprocess.run(
                ["sips", "-s", "format", "png", "-z", str(inner), str(inner), str(src), "--out", str(tmp_inner_png)],
                check=True, capture_output=True, text=True,
            )
            iw, ih, in_rows = _decode_png_rgba(tmp_inner_png.read_bytes())
            pad_left = offset * 4
            out_rows = [bytearray(size * 4) for _ in range(size)]
            for y in range(min(ih, size - offset)):
                out_rows[offset + y][pad_left:pad_left + iw * 4] = in_rows[y][:iw * 4]
            dest.write_bytes(_encode_png_rgba(size, size, out_rows))
        finally:
            tmp_inner_png.unlink(missing_ok=True)
        return

    raise RuntimeError("Pillow (PIL) is required on non-macOS systems: pip install pillow")


def generate_monochrome_image(src: Path, dest: Path, size: int, scale: float = DEFAULT_ADAPTIVE_SCALE):
    if not HAS_PIL:
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    scale = max(0.2, min(1.0, float(scale)))
    inner = size if scale >= 0.99 else max(1, int(round(size * scale)))
    offset = (size - inner) // 2

    with Image.open(src) as img:
        rgba = img.convert("RGBA").resize((inner, inner), Image.Resampling.LANCZOS)
        alpha = rgba.getchannel("A")
        mono = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        glyph = Image.new("RGBA", (inner, inner), (0, 0, 0, 255))
        glyph.putalpha(alpha)
        mono.paste(glyph, (offset, offset), mask=alpha)
        mono.save(dest, format="PNG")


def platform_cfg(config: dict, platform: str) -> dict:
    platforms = config.get("platforms") or {}
    p_cfg = dict(platforms.get(platform) or {})
    return {
        "enabled": p_cfg.get("enabled", True),
        "app_name": p_cfg.get("app_name") or config.get("app_name"),
        "package_name": p_cfg.get("package_name") or config.get("package_name"),
        "app_icon": p_cfg.get("app_icon") or config.get("app_icon"),
        "ios_background_color": p_cfg.get("ios_background_color") or config.get("ios_background_color") or "#FFFFFF",
        "launch_image": p_cfg.get("launch_image", False),
        "adaptive_background": p_cfg.get("adaptive_background") if "adaptive_background" in p_cfg else config.get("adaptive_background"),
        "adaptive_foreground": p_cfg.get("adaptive_foreground") or config.get("adaptive_foreground"),
        "adaptive_foreground_scale": float(p_cfg.get("adaptive_foreground_scale", config.get("adaptive_foreground_scale", DEFAULT_ADAPTIVE_SCALE))),
        "monochrome_icon": p_cfg.get("monochrome_icon") or config.get("monochrome_icon"),
        "maskable_background": p_cfg.get("maskable_background") or config.get("maskable_background"),
    }


def _ensure_ios_include_all_appicons(root: Path):
    pbx = root / "ios" / "Runner.xcodeproj" / "project.pbxproj"
    if not pbx.exists():
        return
    content = pbx.read_text(encoding="utf-8")
    if "ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;" in content:
        return
    if "ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = NO;" in content:
        content = content.replace(
            "ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = NO;",
            "ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;",
        )
    else:
        content = re.sub(
            r"([ \t]*ASSETCATALOG_COMPILER_APPICON_NAME\s*=\s*AppIcon;)",
            r"\1\n\t\t\t\tASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;",
            content,
        )
    pbx.write_text(content, encoding="utf-8")
    print("[iOS] Enabled ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES in project.pbxproj.")


def update_ios_icons(root: Path, cfg: dict, alternate_icons: dict):
    ios_dir = root / "ios" / "Runner"
    if not ios_dir.exists():
        print("[iOS] Skipped icons (ios/Runner not found)")
        return

    xcassets_dir = ios_dir / "Assets.xcassets"
    appicon_dir = xcassets_dir / "AppIcon.appiconset"

    src_rel = cfg["app_icon"]
    if src_rel:
        src = root / src_rel
        if not src.exists():
            raise FileNotFoundError(f"iOS app_icon not found: {src}")
        for filename, px in IOS_APP_ICONS:
            resize_image(src, appicon_dir / filename, px, remove_alpha=True, bg_hex=cfg["ios_background_color"])
        print(f"[iOS] Updated {len(IOS_APP_ICONS)} opaque AppIcon PNGs (no alpha).")

        if cfg["launch_image"]:
            launch_dir = xcassets_dir / "LaunchImage.imageset"
            for filename, px in IOS_LAUNCH_IMAGES:
                resize_image(src, launch_dir / filename, px, remove_alpha=True, bg_hex=cfg["ios_background_color"])
            print("[iOS] Updated 3 LaunchImage PNGs.")

    if alternate_icons:
        contents_src = appicon_dir / "Contents.json"
        for name, item in alternate_icons.items():
            icon_rel = item.get("icon") if isinstance(item, dict) else item
            src = root / icon_rel
            if not src.exists():
                raise FileNotFoundError(f"Alternate icon '{name}' not found: {src}")

            alt_set_dir = xcassets_dir / f"{name}.appiconset"
            alt_set_dir.mkdir(parents=True, exist_ok=True)
            if contents_src.exists():
                shutil.copy2(contents_src, alt_set_dir / "Contents.json")
            for filename, px in IOS_APP_ICONS:
                resize_image(src, alt_set_dir / filename, px, remove_alpha=True, bg_hex=cfg["ios_background_color"])

        _ensure_ios_include_all_appicons(root)

        # Remove stale unbundled AlternateIcons folder & manual Info.plist entries so actool manages them
        stale_alt_dir = ios_dir / "AlternateIcons"
        if stale_alt_dir.exists():
            shutil.rmtree(stale_alt_dir, ignore_errors=True)

        info_plist = ios_dir / "Info.plist"
        if info_plist.exists():
            with open(info_plist, "rb") as f:
                plist = plistlib.load(f)
            changed = False
            for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
                if isinstance(plist.get(key), dict) and "CFBundleAlternateIcons" in plist[key]:
                    del plist[key]["CFBundleAlternateIcons"]
                    if not plist[key]:
                        del plist[key]
                    changed = True
            if changed:
                with open(info_plist, "wb") as f:
                    plistlib.dump(plist, f)

        print(f"[iOS] Generated {len(alternate_icons)} alternate .appiconset(s) in Assets.xcassets.")


def update_ios_name(root: Path, app_name: str):
    info_plist = root / "ios" / "Runner" / "Info.plist"
    if not info_plist.exists() or not app_name:
        return
    with open(info_plist, "rb") as f:
        plist = plistlib.load(f)
    plist["CFBundleDisplayName"] = app_name
    plist["CFBundleName"] = app_name
    with open(info_plist, "wb") as f:
        plistlib.dump(plist, f)
    print(f"[iOS] Updated app name -> '{app_name}'")


def update_ios_package(root: Path, package_name: str):
    pbx = root / "ios" / "Runner.xcodeproj" / "project.pbxproj"
    if not pbx.exists() or not package_name:
        return
    content = pbx.read_text(encoding="utf-8")
    content = re.sub(
        r"(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)([^;\n]+?)(\.RunnerTests)?;",
        lambda m: f"{m.group(1)}{package_name}{m.group(3) or ''};",
        content,
    )
    pbx.write_text(content, encoding="utf-8")
    print(f"[iOS] Updated bundle identifier -> '{package_name}'")


def _write_android_colors_xml(values_dir: Path, color_map: dict[str, str]):
    values_dir.mkdir(parents=True, exist_ok=True)
    colors_xml = values_dir / "colors.xml"
    if colors_xml.exists():
        try:
            tree = ET.parse(colors_xml)
            root_el = tree.getroot()
        except ET.ParseError:
            root_el = ET.Element("resources")
            tree = ET.ElementTree(root_el)
    else:
        root_el = ET.Element("resources")
        tree = ET.ElementTree(root_el)

    existing = {el.get("name"): el for el in root_el.findall("color") if el.get("name")}
    for key, val in color_map.items():
        if key in existing:
            existing[key].text = val
        else:
            el = ET.SubElement(root_el, "color")
            el.set("name", key)
            el.text = val

    ET.indent(tree, space="    ")
    tree.write(colors_xml, encoding="utf-8", xml_declaration=True)


def _write_adaptive_xml(anydpi_dir: Path, xml_name: str, bg_name: str, fg_name: str, mono_name: str | None = None):
    anydpi_dir.mkdir(parents=True, exist_ok=True)
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">',
        f'    <background android:drawable="@color/{bg_name}"/>',
        f'    <foreground android:drawable="@mipmap/{fg_name}"/>',
    ]
    if mono_name:
        lines.append(f'    <monochrome android:drawable="@mipmap/{mono_name}"/>')
    lines.append('</adaptive-icon>')
    (anydpi_dir / f"{xml_name}.xml").write_text("\n".join(lines) + "\n", encoding="utf-8")


def update_android_icons(root: Path, cfg: dict, alternate_icons: dict):
    res_dir = root / "android" / "app" / "src" / "main" / "res"
    if not res_dir.exists():
        print("[Android] Skipped icons (android/app/src/main/res not found)")
        return

    anydpi_dir = res_dir / "mipmap-anydpi-v26"
    values_dir = res_dir / "values"
    color_map: dict[str, str] = {}
    fg_scale = cfg["adaptive_foreground_scale"]

    src_rel = cfg["app_icon"]
    if src_rel:
        src = root / src_rel
        if not src.exists():
            raise FileNotFoundError(f"Android app_icon not found: {src}")

        fg_rel = cfg.get("adaptive_foreground")
        fg_src = root / fg_rel if fg_rel else src
        if not fg_src.exists():
            raise FileNotFoundError(f"Android adaptive_foreground not found: {fg_src}")

        bg_color = cfg["adaptive_background"] or sample_corner_bg_hex(fg_src, "#FFFFFF")
        color_map["ic_launcher_background"] = bg_color

        for folder, px in ANDROID_MIPMAPS.items():
            resize_image(src, res_dir / folder / "ic_launcher.png", px, remove_alpha=False)
            resize_image(src, res_dir / folder / "ic_launcher_round.png", px, remove_alpha=False)
        for folder, px in ANDROID_ADAPTIVE_MIPMAPS.items():
            resize_padded_image(fg_src, res_dir / folder / "ic_launcher_foreground.png", px, scale=fg_scale, remove_alpha=False)

        mono_rel = cfg.get("monochrome_icon")
        mono_src = root / mono_rel if mono_rel else (fg_src if has_meaningful_alpha(fg_src) else None)
        if mono_src is not None:
            if not mono_src.exists():
                raise FileNotFoundError(f"Android monochrome_icon not found: {mono_src}")
            if HAS_PIL:
                for folder, px in ANDROID_ADAPTIVE_MIPMAPS.items():
                    generate_monochrome_image(mono_src, res_dir / folder / "ic_launcher_monochrome.png", px, scale=fg_scale)
                mono_res = "ic_launcher_monochrome"
            else:
                mono_res = None
        else:
            mono_res = None

        _write_adaptive_xml(anydpi_dir, "ic_launcher", "ic_launcher_background", "ic_launcher_foreground", mono_res)
        _write_adaptive_xml(anydpi_dir, "ic_launcher_round", "ic_launcher_background", "ic_launcher_foreground", mono_res)
        print(f"[Android] Updated standard, round & adaptive (scale={fg_scale:.2f}) ic_launcher icons.")

    if alternate_icons:
        for name, item in alternate_icons.items():
            item_dict = item if isinstance(item, dict) else {"icon": item}
            icon_rel = item_dict.get("icon")
            src = root / icon_rel
            if not src.exists():
                raise FileNotFoundError(f"Alternate icon '{name}' not found: {src}")

            fg_rel = item_dict.get("adaptive_foreground")
            fg_src = root / fg_rel if fg_rel else src
            if not fg_src.exists():
                raise FileNotFoundError(f"Alternate icon '{name}' adaptive_foreground not found: {fg_src}")

            alt_scale = float(item_dict.get("adaptive_foreground_scale", fg_scale))
            alt_bg = item_dict.get("adaptive_background") or cfg["adaptive_background"] or sample_corner_bg_hex(fg_src, "#FFFFFF")
            alt_bg_name = f"ic_launcher_{name}_background"
            color_map[alt_bg_name] = alt_bg

            for folder, px in ANDROID_MIPMAPS.items():
                resize_image(src, res_dir / folder / f"ic_launcher_{name}.png", px, remove_alpha=False)
            for folder, px in ANDROID_ADAPTIVE_MIPMAPS.items():
                resize_padded_image(fg_src, res_dir / folder / f"ic_launcher_{name}_foreground.png", px, scale=alt_scale, remove_alpha=False)

            alt_mono_rel = item_dict.get("monochrome_icon")
            alt_mono_src = root / alt_mono_rel if alt_mono_rel else (fg_src if has_meaningful_alpha(fg_src) else None)
            if alt_mono_src is not None and HAS_PIL:
                if not alt_mono_src.exists():
                    raise FileNotFoundError(f"Alternate icon '{name}' monochrome_icon not found: {alt_mono_src}")
                for folder, px in ANDROID_ADAPTIVE_MIPMAPS.items():
                    generate_monochrome_image(alt_mono_src, res_dir / folder / f"ic_launcher_{name}_monochrome.png", px, scale=alt_scale)
                alt_mono_res = f"ic_launcher_{name}_monochrome"
            else:
                alt_mono_res = None

            _write_adaptive_xml(anydpi_dir, f"ic_launcher_{name}", alt_bg_name, f"ic_launcher_{name}_foreground", alt_mono_res)

        _register_android_aliases(root, cfg, alternate_icons)

    if color_map:
        _write_android_colors_xml(values_dir, color_map)


def _register_android_aliases(root: Path, cfg: dict, alternate_icons: dict):
    manifest_path = root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.exists():
        return
    ET.register_namespace("android", "http://schemas.android.com/apk/res/android")
    tree = ET.parse(manifest_path)
    manifest_root = tree.getroot()
    ns = "{http://schemas.android.com/apk/res/android}"
    app_el = manifest_root.find("application")
    if app_el is None:
        return

    # Remove previously generated app_brand_kit aliases & metadata
    for el in list(app_el):
        if el.tag == "activity-alias" and "AppBrandAlias_" in (el.get(f"{ns}name") or ""):
            app_el.remove(el)
        if el.tag == "meta-data" and el.get(f"{ns}name") == "app_brand_kit.aliases":
            app_el.remove(el)

    pkg = cfg.get("package_name") or _read_android_package(root) or ""
    default_label = cfg.get("app_name") or app_el.get(f"{ns}label") or "App"

    # Find MainActivity name and move LAUNCHER intent-filter to default alias
    main_activity_name = ".MainActivity"
    for act in app_el.findall("activity"):
        for intent in list(act.findall("intent-filter")):
            cats = [c.get(f"{ns}name") for c in intent.findall("category")]
            if "android.intent.category.LAUNCHER" in cats:
                main_activity_name = act.get(f"{ns}name") or ".MainActivity"
                act.remove(intent)

    def make_alias(alias_suffix: str, icon_res: str, label: str, enabled: str):
        alias = ET.SubElement(app_el, "activity-alias")
        alias.set(f"{ns}name", f"{pkg}.AppBrandAlias_{alias_suffix}" if pkg else f".AppBrandAlias_{alias_suffix}")
        alias.set(f"{ns}targetActivity", main_activity_name)
        alias.set(f"{ns}enabled", enabled)
        alias.set(f"{ns}exported", "true")
        alias.set(f"{ns}icon", icon_res)
        alias.set(f"{ns}label", label)
        inf = ET.SubElement(alias, "intent-filter")
        act = ET.SubElement(inf, "action")
        act.set(f"{ns}name", "android.intent.action.MAIN")
        cat = ET.SubElement(inf, "category")
        cat.set(f"{ns}name", "android.intent.category.LAUNCHER")

    make_alias("default", "@mipmap/ic_launcher", default_label, "true")
    for name, item in alternate_icons.items():
        lbl = item.get("label", default_label) if isinstance(item, dict) else default_label
        make_alias(name, f"@mipmap/ic_launcher_{name}", lbl, "false")

    meta = ET.SubElement(app_el, "meta-data")
    meta.set(f"{ns}name", "app_brand_kit.aliases")
    meta.set(f"{ns}value", ",".join(alternate_icons.keys()))

    ET.indent(tree, space="    ")
    tree.write(manifest_path, encoding="utf-8", xml_declaration=True)
    print(f"[Android] Registered {len(alternate_icons)} activity-aliases in AndroidManifest.xml.")


def _read_android_package(root: Path) -> str | None:
    for gradle in [root / "android" / "app" / "build.gradle.kts", root / "android" / "app" / "build.gradle"]:
        if gradle.exists():
            m = re.search(r'applicationId\s*=?\s*["\']([^"\']+)["\']', gradle.read_text(encoding="utf-8"))
            if m:
                return m.group(1)
    return None


def update_android_name(root: Path, app_name: str):
    manifest_path = root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.exists() or not app_name:
        return
    content = manifest_path.read_text(encoding="utf-8")
    content = re.sub(r'(android:label\s*=\s*")[^"]*(")', rf'\g<1>{app_name}\g<2>', content, count=1)
    manifest_path.write_text(content, encoding="utf-8")
    print(f"[Android] Updated app name -> '{app_name}'")


def update_android_package(root: Path, package_name: str):
    if not package_name:
        return
    for gradle in [root / "android" / "app" / "build.gradle.kts", root / "android" / "app" / "build.gradle"]:
        if gradle.exists():
            text = gradle.read_text(encoding="utf-8")
            text = re.sub(r'(applicationId\s*=?\s*["\'])([^"\']+)(["\'])', rf'\g<1>{package_name}\g<3>', text)
            text = re.sub(r'(namespace\s*=?\s*["\'])([^"\']+)(["\'])', rf'\g<1>{package_name}\g<3>', text)
            gradle.write_text(text, encoding="utf-8")
            print(f"[Android] Updated {gradle.name} -> '{package_name}'")

    for lang in ["kotlin", "java"]:
        src_root = root / "android" / "app" / "src" / "main" / lang
        if not src_root.exists():
            continue
        for ext in [".kt", ".java"]:
            for file in src_root.rglob(f"MainActivity{ext}"):
                text = file.read_text(encoding="utf-8")
                text = re.sub(r"^package\s+[^\s;]+;?", f"package {package_name}" + (";" if ext == ".java" else ""), text, count=1)
                new_dir = src_root.joinpath(*package_name.split("."))
                new_dir.mkdir(parents=True, exist_ok=True)
                new_file = new_dir / file.name
                new_file.write_text(text, encoding="utf-8")
                if new_file != file:
                    file.unlink()
                print(f"[Android] Updated {new_file.relative_to(root)}")


def _ensure_macos_alternate_icons_bundled(macos_dir: Path):
    pbx = macos_dir / "Runner.xcodeproj" / "project.pbxproj"
    if not pbx.exists():
        return
    text = pbx.read_text(encoding="utf-8")
    if "AlternateIcons" in text:
        return
    file_ref_id = "ABAB00010001000100010001"
    build_file_id = "ABAB00010001000100010002"
    text = text.replace(
        "/* Begin PBXBuildFile section */",
        f"/* Begin PBXBuildFile section */\n\t\t{build_file_id} /* AlternateIcons in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref_id} /* AlternateIcons */; }};",
        1,
    )
    text = text.replace(
        "/* Begin PBXFileReference section */",
        f"/* Begin PBXFileReference section */\n\t\t{file_ref_id} /* AlternateIcons */ = {{isa = PBXFileReference; lastKnownFileType = folder; path = AlternateIcons; sourceTree = \"<group>\"; }};",
        1,
    )
    text = re.sub(
        r"(/\* Runner \*/ = \{\s*isa = PBXGroup;\s*children = \()",
        rf"\1\n\t\t\t\t{file_ref_id} /* AlternateIcons */,",
        text,
        count=1,
    )
    text = re.sub(
        r"(/\* Resources \*/ = \{\s*isa = PBXResourcesBuildPhase;[^}]*?files = \()",
        rf"\1\n\t\t\t\t{build_file_id} /* AlternateIcons in Resources */,",
        text,
        count=1,
        flags=re.DOTALL,
    )
    pbx.write_text(text, encoding="utf-8")
    print("[macOS] Registered AlternateIcons folder in Runner.xcodeproj.")


def _ensure_cmake_install_dir(cmake_path: Path, marker: str, install_snippet: str):
    if not cmake_path.exists():
        return
    text = cmake_path.read_text(encoding="utf-8")
    if marker in text:
        return
    text = text.rstrip() + "\n\n" + install_snippet + "\n"
    cmake_path.write_text(text, encoding="utf-8")


def _resolve_alt_src(root: Path, name: str, item) -> Path:
    if not re.match(r"^[A-Za-z0-9_-]+$", str(name)):
        raise ValueError(f"Invalid alternate icon name '{name}'. Use letters, digits, '_' or '-'.")
    icon_rel = item.get("icon") if isinstance(item, dict) else item
    if not icon_rel:
        raise ValueError(f"Alternate icon '{name}' is missing 'icon' path.")
    src = root / icon_rel
    if not src.exists():
        raise FileNotFoundError(f"Alternate icon '{name}' not found: {src}")
    return src


def update_web(root: Path, cfg: dict, mode: str, alternate_icons: dict):
    web_dir = root / "web"
    if not web_dir.exists():
        return
    if mode in ("all", "icon"):
        if cfg["app_icon"]:
            src = root / cfg["app_icon"]
            if not src.exists():
                raise FileNotFoundError(f"Web app_icon not found: {src}")
            resize_image(src, web_dir / "favicon.png", 32)
            for name, px in [("Icon-192.png", 192), ("Icon-512.png", 512)]:
                resize_image(src, web_dir / "icons" / name, px)
            mask_bg = cfg["maskable_background"] or cfg["adaptive_background"] or sample_corner_bg_hex(src, "#FFFFFF")
            for name, px in [("Icon-maskable-192.png", 192), ("Icon-maskable-512.png", 512)]:
                resize_padded_image(
                    src,
                    web_dir / "icons" / name,
                    px,
                    scale=WEB_MASKABLE_SCALE,
                    remove_alpha=True,
                    bg_hex=mask_bg,
                )
            print("[Web] Updated favicon & PWA icons (with 80% opaque maskable safe-zone).")
        if alternate_icons:
            for name, item in alternate_icons.items():
                alt_src = _resolve_alt_src(root, name, item)
                resize_image(alt_src, web_dir / "icons" / f"alt_{name}.png", 64)
            print(f"[Web] Generated {len(alternate_icons)} runtime alternate favicon PNG(s).")
    if mode in ("all", "name") and cfg["app_name"]:
        manifest = web_dir / "manifest.json"
        if manifest.exists():
            data = json.loads(manifest.read_text(encoding="utf-8"))
            data["name"] = cfg["app_name"]
            data["short_name"] = cfg["app_name"]
            manifest.write_text(json.dumps(data, indent=4) + "\n", encoding="utf-8")
        index_html = web_dir / "index.html"
        if index_html.exists():
            html = re.sub(r"<title>.*?</title>", f"<title>{cfg['app_name']}</title>", index_html.read_text(encoding="utf-8"))
            index_html.write_text(html, encoding="utf-8")
        print(f"[Web] Updated app name -> '{cfg['app_name']}'")


def update_macos(root: Path, cfg: dict, mode: str, alternate_icons: dict):
    macos_dir = root / "macos"
    if not macos_dir.exists():
        return
    if mode in ("all", "icon"):
        if cfg["app_icon"]:
            src = root / cfg["app_icon"]
            if not src.exists():
                raise FileNotFoundError(f"macOS app_icon not found: {src}")
            appicon_dir = macos_dir / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
            for filename, px in MACOS_ICONS:
                resize_image(src, appicon_dir / filename, px)
            print("[macOS] Updated AppIcon PNGs.")
        if alternate_icons:
            alt_dir = macos_dir / "Runner" / "AlternateIcons"
            alt_dir.mkdir(parents=True, exist_ok=True)
            for name, item in alternate_icons.items():
                alt_src = _resolve_alt_src(root, name, item)
                resize_image(alt_src, alt_dir / f"{name}.png", 512)
            _ensure_macos_alternate_icons_bundled(macos_dir)
            print(f"[macOS] Generated {len(alternate_icons)} runtime Dock icon PNG(s).")
    xcconfig = macos_dir / "Runner" / "Configs" / "AppInfo.xcconfig"
    if xcconfig.exists():
        text = xcconfig.read_text(encoding="utf-8")
        if mode in ("all", "name") and cfg["app_name"]:
            text = re.sub(r"^PRODUCT_NAME\s*=.*$", f"PRODUCT_NAME = {cfg['app_name']}", text, flags=re.MULTILINE)
        if mode in ("all", "package") and cfg["package_name"]:
            text = re.sub(r"^PRODUCT_BUNDLE_IDENTIFIER\s*=.*$", f"PRODUCT_BUNDLE_IDENTIFIER = {cfg['package_name']}", text, flags=re.MULTILINE)
        xcconfig.write_text(text, encoding="utf-8")


def _write_ico_from_pngs(png_entries: list[tuple[int, bytes]], dest: Path):
    count = len(png_entries)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    directory = bytearray()
    payload = bytearray()
    for px, data in png_entries:
        dim = 0 if px >= 256 else px
        directory += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        payload += data
        offset += len(data)
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(header + bytes(directory) + bytes(payload))


def _build_ico_file(src: Path, dest: Path):
    ico_entries = []
    with tempfile.TemporaryDirectory() as td:
        for px in [16, 32, 48, 64, 128, 256]:
            tmp_png = Path(td) / f"win_{px}.png"
            resize_image(src, tmp_png, px)
            ico_entries.append((px, tmp_png.read_bytes()))
    _write_ico_from_pngs(ico_entries, dest)


def update_windows(root: Path, cfg: dict, mode: str, alternate_icons: dict):
    win_dir = root / "windows"
    if not win_dir.exists():
        return
    if mode in ("all", "icon"):
        res_bundle_dir = win_dir / "runner" / "resources" / "app_brand_kit"
        if cfg["app_icon"]:
            src = root / cfg["app_icon"]
            if not src.exists():
                raise FileNotFoundError(f"Windows app_icon not found: {src}")
            _build_ico_file(src, win_dir / "runner" / "resources" / "app_icon.ico")
            _build_ico_file(src, res_bundle_dir / "default.ico")
            print("[Windows] Updated app_icon.ico & runtime default.ico.")
        if alternate_icons:
            for name, item in alternate_icons.items():
                alt_src = _resolve_alt_src(root, name, item)
                _build_ico_file(alt_src, res_bundle_dir / f"{name}.ico")
            _ensure_cmake_install_dir(
                win_dir / "CMakeLists.txt",
                "runner/resources/app_brand_kit",
                'install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/runner/resources/app_brand_kit"\n'
                '  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)',
            )
            print(f"[Windows] Generated {len(alternate_icons)} runtime alternate .ico file(s).")
    if mode in ("all", "name") and cfg["app_name"]:
        rc = win_dir / "runner" / "Runner.rc"
        if rc.exists():
            text = rc.read_text(encoding="utf-8", errors="ignore")
            for key in ("FileDescription", "InternalName", "ProductName"):
                text = re.sub(rf'(VALUE\s+"{key}",\s*")[^"]*(")', rf'\g<1>{cfg["app_name"]}\g<2>', text)
            rc.write_text(text, encoding="utf-8")
        main_cpp = win_dir / "runner" / "main.cpp"
        if main_cpp.exists():
            cpp = main_cpp.read_text(encoding="utf-8", errors="ignore")
            cpp = re.sub(r'(window\.Create\(L")[^"]*(")', rf'\g<1>{cfg["app_name"]}\g<2>', cpp)
            main_cpp.write_text(cpp, encoding="utf-8")
        print(f"[Windows] Updated app name -> '{cfg['app_name']}'")
    if mode in ("all", "package") and cfg["package_name"]:
        cmake = win_dir / "CMakeLists.txt"
        if cmake.exists():
            text = cmake.read_text(encoding="utf-8")
            binary_name = cfg["package_name"].split(".")[-1]
            text = re.sub(r'set\(BINARY_NAME\s+"[^"]+"\)', f'set(BINARY_NAME "{binary_name}")', text)
            cmake.write_text(text, encoding="utf-8")
            print(f"[Windows] Updated BINARY_NAME -> '{binary_name}'")


def update_linux(root: Path, cfg: dict, mode: str, alternate_icons: dict):
    linux_dir = root / "linux"
    if not linux_dir.exists():
        return
    if mode in ("all", "icon"):
        data_dir = linux_dir / "data" / "app_brand_kit"
        has_runtime = False
        if cfg["app_icon"]:
            src = root / cfg["app_icon"]
            if not src.exists():
                raise FileNotFoundError(f"Linux app_icon not found: {src}")
            resize_image(src, data_dir / "default.png", 256)
            has_runtime = True
        if alternate_icons:
            for name, item in alternate_icons.items():
                alt_src = _resolve_alt_src(root, name, item)
                resize_image(alt_src, data_dir / f"{name}.png", 256)
            has_runtime = True
            print(f"[Linux] Generated {len(alternate_icons)} runtime alternate PNG(s).")
        if has_runtime:
            _ensure_cmake_install_dir(
                linux_dir / "CMakeLists.txt",
                "data/app_brand_kit",
                'install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/data/app_brand_kit"\n'
                '  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)',
            )
    if mode in ("all", "name") and cfg["app_name"]:
        my_app = linux_dir / "runner" / "my_application.cc"
        if my_app.exists():
            text = my_app.read_text(encoding="utf-8", errors="ignore")
            text = re.sub(r'(gtk_header_bar_set_title\([^,]+,\s*")[^"]*("\))', rf'\g<1>{cfg["app_name"]}\g<2>', text)
            text = re.sub(r'(gtk_window_set_title\([^,]+,\s*")[^"]*("\))', rf'\g<1>{cfg["app_name"]}\g<2>', text)
            my_app.write_text(text, encoding="utf-8")
        print(f"[Linux] Updated app name -> '{cfg['app_name']}'")
    if mode in ("all", "package") and cfg["package_name"]:
        cmake = linux_dir / "CMakeLists.txt"
        if cmake.exists():
            text = cmake.read_text(encoding="utf-8")
            text = re.sub(r'set\(APPLICATION_ID\s+"[^"]+"\)', f'set(APPLICATION_ID "{cfg["package_name"]}")', text)
            cmake.write_text(text, encoding="utf-8")
            print(f"[Linux] Updated APPLICATION_ID -> '{cfg['package_name']}'")


def main():
    payload = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    root = Path(payload["project_root"])
    mode = payload["mode"]
    platforms_filter = payload.get("platforms_filter")
    config = payload["config"]
    alternate_icons = config.get("alternate_icons") or {}

    targets = platforms_filter or ALL_PLATFORMS
    if "all" in targets:
        targets = ALL_PLATFORMS
    for plat in targets:
        cfg = platform_cfg(config, plat)
        if not cfg["enabled"] and not platforms_filter:
            continue

        if plat == "ios":
            if mode in ("all", "package") and cfg["package_name"]:
                update_ios_package(root, cfg["package_name"])
            if mode in ("all", "name") and cfg["app_name"]:
                update_ios_name(root, cfg["app_name"])
            if mode in ("all", "icon"):
                update_ios_icons(root, cfg, alternate_icons)
        elif plat == "android":
            if mode in ("all", "package") and cfg["package_name"]:
                update_android_package(root, cfg["package_name"])
            if mode in ("all", "name") and cfg["app_name"]:
                update_android_name(root, cfg["app_name"])
            if mode in ("all", "icon"):
                update_android_icons(root, cfg, alternate_icons)
        elif plat == "web":
            update_web(root, cfg, mode, alternate_icons)
        elif plat == "macos":
            update_macos(root, cfg, mode, alternate_icons)
        elif plat == "windows":
            update_windows(root, cfg, mode, alternate_icons)
        elif plat == "linux":
            update_linux(root, cfg, mode, alternate_icons)

    print("Done.")


if __name__ == "__main__":
    main()
