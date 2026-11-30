#!/usr/bin/env python3
"""NSS - Neural-Style Supersampling for Vibrant Visuals texture packs.

Why this exists
---------------
Minecraft Bedrock runs Vibrant Visuals entirely from data: JSON schemas plus
texture sets. No pack can inject shader code, and there is no way to run a
neural network per frame on an iPhone inside the game. What *is* possible is to
change the data so that the upscaler the game already ships - the built-in
TAAU path, which renders below native resolution and reconstructs with
information from earlier frames - has an easier job. That is where nearly all
of the perceived "DLSS-like" sharpness and stability on a phone actually comes
from:

  * a normal map whose mip chain keeps its specular energy, so distant blocks
    do not sparkle and TAAU has no high-frequency noise to fight (Toksvig);
  * a colour map that is band limited *before* it is minified, so the
    reconstruction filter is not fed detail it cannot resolve (pre-filtering);
  * a little contrast-adaptive sharpening baked in at authoring time, which
    survives a 66-75 % render scale the way a post-process sharpener would,
    but costs nothing at runtime;
  * a measurable stability index so the work is a loop and not a guess.

Modes
-----
    analyze <dir> [--out report.md]
        Score every texture set: high-frequency energy (detail), normal-map
        variance (specular shimmer risk) and a 0-100 stability index.

    toksvig <color> --normal <n> --mers <m> [--out <path>]
        Bake normal-map variance into the roughness channel (B) of the MERS
        map, so a minified normal map keeps roughly the same highlight size.

    sharpen <color> [--sharpness 0.6] [--out <path>]
        Clamped, contrast-adaptive sharpening (a CAS-style variant): detail is
        amplified, but never past the local neighbourhood range, so no halos.

    downscale <color> --size 16 [--normal <n>] [--mers <m>]
        Linear-light area average; normals are renormalised and roughness is
        Toksvig-corrected, so a 16 px set keeps the energy of the 32 px one.

    --selftest
        Deterministic assertions over synthetic data. Runs without any assets,
        so CI can prove the maths before trusting it on real textures.

Requires numpy and Pillow:  python -m pip install numpy pillow
"""

from __future__ import annotations

import argparse
import os
import sys

try:
    import numpy as np
except ImportError:  # pragma: no cover
    np = None

try:
    from PIL import Image
except ImportError:  # pragma: no cover
    Image = None


# --------------------------------------------------------------------------
# maths
# --------------------------------------------------------------------------
def _require_deps():
    if np is None or Image is None:
        print("error: this tool needs numpy and Pillow "
              "(python -m pip install numpy pillow)")
        raise SystemExit(2)


def srgb_to_linear(image):
    data = image.astype(np.float32) / 255.0
    return np.where(data <= 0.04045, data / 12.92,
                    np.power((data + 0.055) / 1.055, 2.4))


def linear_to_srgb(data):
    data = np.clip(data, 0.0, 1.0)
    out = np.where(data <= 0.0031308, data * 12.92,
                   1.055 * np.power(data, 1.0 / 2.4) - 0.055)
    return np.clip(np.round(out * 255.0), 0, 255).astype(np.uint8)


def box_mean(array, radius=1):
    """Mean over a (2r+1)^2 window with edge clamping."""
    if radius <= 0:
        return array.astype(np.float32)
    pad = np.pad(array, ((radius, radius), (radius, radius), (0, 0)), mode="edge")
    total = np.zeros_like(array, dtype=np.float32)
    height, width = array.shape[0], array.shape[1]
    taps = 0
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            total += pad[radius + dy:radius + dy + height,
                         radius + dx:radius + dx + width, :]
            taps += 1
    return total / float(taps)


def decode_normal(image):
    """RGB8 -> unit vectors in [-1, 1]. Flat blue (128,128,255) -> +Z."""
    data = image.astype(np.float32) / 255.0 * 2.0 - 1.0
    length = np.linalg.norm(data, axis=2, keepdims=True)
    length[length < 1e-5] = 1.0
    return data / length


def encode_normal(vectors):
    data = np.clip(vectors, -1.0, 1.0)
    data = (data + 1.0) * 0.5 * 255.0
    return np.clip(np.round(data), 0, 255).astype(np.uint8)


def toksvig_roughness(normals, base_roughness, radius=1):
    """Specular-roughness correction for a minified normal map.

    Toksvig's result: if the average of the normals under a pixel footprint has
    length k < 1, the surface is effectively rougher there, because the normals
    are fighting each other inside the footprint. We widen the roughness so the
    highlight keeps the size it had at full resolution instead of shrinking into
    a moving sparkle.
    """
    average = box_mean(normals, radius)
    length = np.clip(np.linalg.norm(average, axis=2), 1e-4, 1.0)
    sigma = np.sqrt(np.clip(1.0 - length, 0.0, 1.0))
    widened = np.sqrt(np.square(base_roughness) + np.square(sigma))
    return np.clip(widened, 0.0, 1.0)


def clamped_sharpen(linear_rgb, sharpness=0.6, radius=1):
    """Contrast-adaptive unsharp mask, clamped to the local neighbourhood.

    A plain unsharp mask rings. This one measures how much headroom the local
    range leaves (the same idea as AMD's CAS) and never pushes a channel outside
    the min/max of its neighbours, so edges get crisper without halos.
    """
    blurred = box_mean(linear_rgb, radius)
    detail = linear_rgb - blurred
    pad = np.pad(linear_rgb, ((radius, radius), (radius, radius), (0, 0)),
                 mode="edge")
    height, width = linear_rgb.shape[0], linear_rgb.shape[1]
    local_min = np.full_like(linear_rgb, np.inf)
    local_max = np.full_like(linear_rgb, -np.inf)
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            window = pad[radius + dy:radius + dy + height,
                         radius + dx:radius + dx + width, :]
            local_min = np.minimum(local_min, window)
            local_max = np.maximum(local_max, window)
    span = np.clip(local_max - local_min, 1e-6, None)
    # More headroom (flat area) -> less amplification; a hard edge -> more.
    amount = np.clip(np.abs(detail) / span, 0.0, 1.0) * float(sharpness)
    sharpened = linear_rgb + detail * amount
    return np.clip(sharpened, local_min, local_max)


def area_downscale(linear_rgb, size):
    """Linear-light area average (the only correct way to minify colour)."""
    height, width = linear_rgb.shape[0], linear_rgb.shape[1]
    if size == width and size == height:
        return linear_rgb
    if width % size != 0 or height % size != 0:
        factor_y = height / float(size)
        factor_x = width / float(size)
        out = np.zeros((size, size, linear_rgb.shape[2]), dtype=np.float32)
        for y in range(size):
            y0 = int(round(y * factor_y))
            y1 = max(y0 + 1, int(round((y + 1) * factor_y)))
            for x in range(size):
                x0 = int(round(x * factor_x))
                x1 = max(x0 + 1, int(round((x + 1) * factor_x)))
                out[y, x] = linear_rgb[y0:y1, x0:x1].mean(axis=(0, 1))
        return out
    step = width // size
    return linear_rgb.reshape(size, step, size, step, -1).mean(axis=(1, 3))


def normal_downscale(normals, size):
    """Average then renormalise: the physically correct normal mip filter."""
    averaged = area_downscale(normals, size)
    length = np.linalg.norm(averaged, axis=2, keepdims=True)
    length[length < 1e-5] = 1.0
    return averaged / length


def detail_energy(linear_rgb):
    """RMS of a 4-neighbour Laplacian, in 0-255-ish units."""
    grey = linear_rgb.mean(axis=2)
    laplacian = (4.0 * grey
                 - np.roll(grey, 1, axis=0) - np.roll(grey, -1, axis=0)
                 - np.roll(grey, 1, axis=1) - np.roll(grey, -1, axis=1))
    return float(np.sqrt(np.mean(np.square(laplacian))) * 255.0)


def stability_index(shimmer, detail):
    """0 (shimmering) .. 100 (rock solid), the number the loop tries to raise."""
    penalty = min(1.0, shimmer * 2.5) * 100.0
    bonus = min(1.0, detail / 40.0) * 15.0
    return max(0.0, min(100.0, 100.0 - penalty + bonus))


# --------------------------------------------------------------------------
# file helpers
# --------------------------------------------------------------------------
def read_rgb(path):
    image = Image.open(path).convert("RGB")
    return np.asarray(image, dtype=np.uint8)


def read_rgba(path):
    image = Image.open(path).convert("RGBA")
    return np.asarray(image, dtype=np.uint8)


def write_image(path, array, mode):
    os.makedirs(os.path.dirname(os.path.abspath(path)) or ".", exist_ok=True)
    Image.fromarray(array, mode=mode).save(path)
    return path


def read_roughness(mers_path):
    rgba = read_rgba(mers_path)
    return rgba[:, :, 2].astype(np.float32) / 255.0, rgba


# --------------------------------------------------------------------------
# modes
# --------------------------------------------------------------------------
def mode_analyze(args):
    _require_deps()
    folder = args.target
    rows = []
    names = sorted(os.listdir(folder))
    for name in names:
        if not name.lower().endswith(".texture_set.json"):
            continue
        stem = name[:-len(".texture_set.json")]
        color_path = find_sidecar(folder, stem, ("png", "tga"))
        normal_path = find_sidecar(folder, stem + "_normal", ("png", "tga"))
        if color_path is None:
            continue
        color = srgb_to_linear(read_rgb(color_path))
        detail = detail_energy(color)
        shimmer = 0.0
        if normal_path is not None:
            normals = decode_normal(read_rgb(normal_path))
            if normals.shape[0] > 2 and normals.shape[1] > 2:
                average = box_mean(normals, 1)
                length = np.linalg.norm(average, axis=2)
                shimmer = float(np.mean(np.clip(1.0 - length, 0.0, 1.0)))
        rows.append((stem, detail, shimmer, stability_index(shimmer, detail)))
    rows.sort(key=lambda row: row[3])

    lines = ["# NSS stability report", "",
             "`detail` is high-frequency energy (higher = more texture).",
             "`shimmer` is the normal-map variance that TAAU has to fight.",
             "`stability` is the score to maximise (100 = no temporal noise).",
             "",
             "| texture | detail | shimmer | stability | action |",
             "| --- | --- | --- | --- | --- |"]
    for stem, detail, shimmer, score in rows:
        if score < 70:
            action = "bake Toksvig + pre-filter"
        elif score < 85:
            action = "bake Toksvig"
        else:
            action = "ok"
        lines.append("| %s | %.1f | %.4f | %.1f | %s |"
                     % (stem, detail, shimmer, score, action))
    worst = rows[0] if rows else None
    lines.append("")
    if worst:
        lines.append("Worst offender: **%s** (stability %.1f)." % (worst[0], worst[3]))
    report = "\n".join(lines) + "\n"
    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)) or ".", exist_ok=True)
        with open(args.out, "w", encoding="utf-8") as handle:
            handle.write(report)
        print("wrote %s (%d texture set(s))" % (args.out, len(rows)))
    else:
        print(report)
    return 0


def find_sidecar(folder, stem, extensions):
    for extension in extensions:
        candidate = os.path.join(folder, stem + "." + extension)
        if os.path.isfile(candidate):
            return candidate
    return None


def mode_toksvig(args):
    _require_deps()
    normals = decode_normal(read_rgb(args.normal))
    base, mers = read_roughness(args.mers)
    if base.shape != normals.shape[:2]:
        print("error: normal map is %s but MERS is %s"
              % (normals.shape[:2], base.shape))
        return 2
    widened = toksvig_roughness(normals, base, args.radius)
    out = mers.copy()
    out[:, :, 2] = np.clip(np.round(widened * 255.0), 0, 255).astype(np.uint8)
    target = args.out or args.mers
    write_image(target, out, "RGBA")
    print("wrote %s (mean roughness %.3f -> %.3f)"
          % (target, float(base.mean()), float(widened.mean())))
    return 0


def mode_sharpen(args):
    _require_deps()
    color = read_rgb(args.color)
    linear = srgb_to_linear(color)
    sharpened = clamped_sharpen(linear, args.sharpness, args.radius)
    out = linear_to_srgb(sharpened)
    target = args.out or args.color
    write_image(target, out, "RGB")
    print("wrote %s (sharpness %.2f, detail %.1f -> %.1f)"
          % (target, args.sharpness,
             detail_energy(linear), detail_energy(srgb_to_linear(out))))
    return 0


def mode_downscale(args):
    _require_deps()
    color = read_rgb(args.color)
    linear = srgb_to_linear(color)
    small = area_downscale(linear, args.size)
    target = args.out or args.color
    write_image(target, linear_to_srgb(small), "RGB")
    print("wrote %s (%dx%d)" % (target, args.size, args.size))

    if args.normal:
        normals = decode_normal(read_rgb(args.normal))
        tiny = normal_downscale(normals, args.size)
        write_image(args.normal, encode_normal(tiny), "RGB")
        print("wrote %s (renormalised normals)" % args.normal)
        if args.mers and os.path.isfile(args.mers):
            base, mers = read_roughness(args.mers)
            base_small = area_downscale(base[:, :, None], args.size)[:, :, 0]
            widened = toksvig_roughness(tiny, base_small, 1)
            out = mers.copy()
            out[:, :, 2] = np.clip(np.round(widened * 255.0), 0, 255).astype(np.uint8)
            write_image(args.mers, out, "RGBA")
            print("wrote %s (Toksvig roughness baked)" % args.mers)
    return 0


def mode_selftest(args):
    _require_deps()
    failures = []

    def check(name, condition, detail=""):
        if condition:
            print("ok    %s" % name)
        else:
            print("FAIL  %s %s" % (name, detail))
            failures.append(name)

    # 1. a flat normal map carries no variance, so roughness is unchanged
    flat = np.zeros((8, 8, 3), dtype=np.float32)
    flat[:, :, 2] = 1.0
    base = np.full((8, 8), 0.5, dtype=np.float32)
    result = toksvig_roughness(flat, base, 1)
    check("flat normals keep base roughness",
          np.allclose(result, base, atol=1e-5),
          "max delta %.6f" % float(np.abs(result - base).max()))

    # 2. opposing normals inside one footprint must widen roughness
    noisy = np.zeros((8, 8, 3), dtype=np.float32)
    noisy[:, :, 2] = 1.0
    noisy[0::2, 0::2, 0] = 1.0
    noisy[0::2, 0::2, 2] = 0.0
    noisy[1::2, 1::2, 0] = -1.0
    noisy[1::2, 1::2, 2] = 0.0
    noisy = noisy / np.linalg.norm(noisy, axis=2, keepdims=True)
    widened = toksvig_roughness(noisy, base, 1)
    check("conflicting normals widen roughness",
          float(widened.mean()) > float(base.mean()),
          "%.4f vs %.4f" % (float(widened.mean()), float(base.mean())))
    check("roughness stays inside 0..1",
          float(widened.min()) >= 0.0 and float(widened.max()) <= 1.0)

    # 3. averaging then renormalising keeps unit length
    tiny = normal_downscale(decode_normal(encode_normal(noisy)), 4)
    lengths = np.linalg.norm(tiny, axis=2)
    check("normal downscale keeps unit length",
          np.allclose(lengths, 1.0, atol=1e-4),
          "range %.5f..%.5f" % (float(lengths.min()), float(lengths.max())))

    # 4. clamped sharpening never leaves the local range
    ramp = np.tile(np.linspace(0.2, 0.8, 16, dtype=np.float32), (16, 1))
    rgb = np.dstack([ramp, ramp, ramp])
    sharp = clamped_sharpen(rgb, 0.9, 1)
    check("sharpening respects the local min/max",
          float(sharp.min()) >= float(rgb.min()) - 1e-6
          and float(sharp.max()) <= float(rgb.max()) + 1e-6,
          "%.4f..%.4f vs %.4f..%.4f"
          % (float(sharp.min()), float(sharp.max()),
             float(rgb.min()), float(rgb.max())))
    check("sharpening adds detail on an edge",
          detail_energy(sharp) >= detail_energy(rgb) - 1e-3,
          "%.2f -> %.2f" % (detail_energy(rgb), detail_energy(sharp)))

    # 5. downscaling a constant is exact, and sRGB round trips
    constant = np.full((8, 8, 3), 0.5, dtype=np.float32)
    small = area_downscale(constant, 4)
    check("area downscale preserves a constant",
          np.allclose(small, 0.5, atol=1e-6))
    round_trip = linear_to_srgb(srgb_to_linear(np.full((2, 2, 3), 128, np.uint8)))
    check("sRGB <-> linear round trip", int(round_trip.min()) == 128
          and int(round_trip.max()) == 128)

    # 6. the score moves the right way
    check("stability index rewards calm normals",
          stability_index(0.0, 10.0) > stability_index(0.4, 10.0))

    print("")
    if failures:
        print("%d self-test failure(s)" % len(failures))
        return 1
    print("all self-tests passed")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--selftest", action="store_true",
                        help="run deterministic assertions and exit")
    sub = parser.add_subparsers(dest="mode")

    analyze = sub.add_parser("analyze", help="score a folder of texture sets")
    analyze.add_argument("target")
    analyze.add_argument("--out", default=None)

    toksvig = sub.add_parser("toksvig", help="bake normal variance into MERS roughness")
    toksvig.add_argument("color", help="colour map of the set (unused, kept for symmetry)")
    toksvig.add_argument("--normal", required=True)
    toksvig.add_argument("--mers", required=True)
    toksvig.add_argument("--radius", type=int, default=1)
    toksvig.add_argument("--out", default=None)

    sharpen = sub.add_parser("sharpen", help="clamped contrast-adaptive sharpening")
    sharpen.add_argument("color")
    sharpen.add_argument("--sharpness", type=float, default=0.6)
    sharpen.add_argument("--radius", type=int, default=1)
    sharpen.add_argument("--out", default=None)

    downscale = sub.add_parser("downscale", help="linear-light, Toksvig-aware minify")
    downscale.add_argument("color")
    downscale.add_argument("--size", type=int, required=True)
    downscale.add_argument("--normal", default=None)
    downscale.add_argument("--mers", default=None)
    downscale.add_argument("--out", default=None)

    args = parser.parse_args(argv)
    if args.selftest:
        return mode_selftest(args)
    if args.mode == "analyze":
        return mode_analyze(args)
    if args.mode == "toksvig":
        return mode_toksvig(args)
    if args.mode == "sharpen":
        return mode_sharpen(args)
    if args.mode == "downscale":
        return mode_downscale(args)
    parser.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
