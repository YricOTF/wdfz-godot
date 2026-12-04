"""UV-bake the cast's plaster, soot, damp cotton and wool from geometry and seeded noise."""

from functools import lru_cache

import numpy as np
from PIL import Image, ImageFilter
from scipy.ndimage import distance_transform_edt, gaussian_filter
from scipy.spatial import cKDTree

from student_model import image_material, embed_image


def as_image(values):
    return Image.fromarray(np.clip(values, 0, 255).astype(np.uint8))


@lru_cache(maxsize=9)
def damage(size, seed):
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[:size, :size]

    def grain(period):
        grid = as_image(rng.uniform(0, 255, (size // period + 2, size // period + 2)))
        return np.asarray(grid.resize((size, size), Image.Resampling.BICUBIC), float) / 255

    warp = np.stack([grain(19) - 0.5, grain(21) - 0.5], axis=-1) * 8
    warp += np.stack([grain(4) - 0.5, grain(4) - 0.5], axis=-1) * 1.6
    at = np.stack([x, y], axis=-1) + warp
    fissures = np.zeros((size, size))
    ridge = np.zeros_like(fissures)
    for cell, width, strength in ((49, 1.28, 0.88), (16, 0.88, 0.53)):
        gy, gx = np.mgrid[-1 : size // cell + 2, -1 : size // cell + 2]
        pts = (np.stack([gx, gy], -1) + rng.uniform(0.12, 0.86, (*gx.shape, 2))) * cell
        dist = cKDTree(pts.reshape(-1, 2)).query(at, k=2)[0]
        edge = dist[:, :, 1] - dist[:, :, 0]
        keep = np.clip((grain(58 if cell > 20 else 16) - 0.21) * 2.1, 0, 1)
        fissures = np.maximum(fissures, np.exp(-((edge / width) ** 2)) * keep * strength)
        ridge += np.exp(-(((edge - width * 2.4) / (width * 1.9)) ** 2)) * keep * strength
    return fissures, ridge, grain(20), grain(70), rng.normal(0, 1.8, (size, size))


def raster(uv, polygons, values, size):
    """World coordinates interpolated barycentrically at texel centres, including seam padding."""
    field = np.zeros((size, size, values.shape[1]), np.float32)
    mask = np.zeros((size, size), bool)
    scaled = uv * size - 0.5
    for poly in polygons:
        for i in range(1, len(poly) - 1):
            ids, texids = np.array([poly[0], poly[i], poly[i + 1]]).T
            a, b, c = scaled[texids]
            lo = np.maximum(0, np.floor(np.minimum(np.minimum(a, b), c))).astype(int)
            hi = np.minimum(size - 1, np.ceil(np.maximum(np.maximum(a, b), c))).astype(int)
            if np.any(hi < lo):
                continue
            ab, ac = b - a, c - a
            det = ab[0] * ac[1] - ab[1] * ac[0]
            if abs(det) < 1e-9:
                continue
            y, x = np.mgrid[lo[1] : hi[1] + 1, lo[0] : hi[0] + 1]
            x, y = x - a[0], y - a[1]
            u = (x * ac[1] - y * ac[0]) / det
            v = (ab[0] * y - ab[1] * x) / det
            hit = (u >= -0.001) & (v >= -0.001) & (u + v <= 1.001)
            sel = np.s_[lo[1] : hi[1] + 1, lo[0] : hi[0] + 1]
            p, q, r = values[ids]
            field[sel][hit] = p + u[hit, None] * (q - p) + v[hit, None] * (r - p)
            mask[sel] |= hit
    fill = distance_transform_edt(~mask, return_distances=False, return_indices=True)
    return field[tuple(fill)]


def material(glb, name, albedo, height, gloss, scale=0.60):
    idx = image_material(glb, name, as_image(albedo), 0.95)
    dy, dx = np.gradient(gaussian_filter(height, 0.42))
    normal = np.stack((-dx, dy, np.ones_like(height)), axis=-1)
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    row = glb.doc["materials"][idx]
    row["normalTexture"] = {
        "index": embed_image(glb, name + " relief", as_image((normal * 0.5 + 0.5) * 255), False),
        "scale": scale,
    }
    linear = np.empty((*height.shape, 3))
    linear[:, :, 0] = 255
    linear[:, :, 1] = np.clip(gloss, 0, 1) * 255
    linear[:, :, 2] = 0
    row["pbrMetallicRoughness"]["metallicRoughnessTexture"] = {
        "index": embed_image(glb, name + " roughness", as_image(linear), False)
    }
    return idx


def skin(glb, sources, role, female, positions, faces, eye, mouth):
    size = 768
    soot = role in ("roam", "corridor")
    src = "young_asian_female" if female else "middleage_asian_male"
    path = next(
        n for n in sources.pack.namelist() if n.startswith("skins/" + src + "/") and n.endswith(".png")
    )
    lum = np.asarray(sources.image(path, size).convert("L").resize((size, size)), float)
    crack, ridge, mottle, cloud, grain = damage(size, 14 if female else 8)
    x, y, z = raster(sources.base.uv, faces, positions, size).transpose(2, 0, 1)
    # Local coordinates in metres on the wearer's head; evaluate both sides of every UV seam identically.
    x = x - eye[0]
    y = y - eye[1]
    z = z - eye[2]
    front = np.clip((-z + 0.03) / 0.04, 0, 1)
    orbit = np.exp(-(((abs(x) - 0.031) / 0.024) ** 2) - ((y + 0.003) / 0.018) ** 2) * front
    brow = np.exp(-(((abs(x) - 0.032) / 0.027) ** 2) - ((y - 0.012 - abs(x) * 0.075) / 0.0045) ** 2) * front
    lips = np.exp(-((x / 0.035) ** 4) - ((y - (mouth[1] - eye[1])) / 0.009) ** 2) * front
    edges = np.clip(0.40 + 0.53 * cloud + 0.35 * np.sin(x * 57 + y * 40), 0.20, 1)
    scars = crack * edges * (0.46 + 0.54 * np.clip(np.abs(x) * 21 + 0.45 * cloud, 0, 1))
    if role != "corridor":
        # Shells of blackened skin over the temple, cheek and jaw break locally.
        # Leave the sockets and bridge legible underneath the spalling.
        injury = np.maximum(
            np.exp(-(((x + 0.051) / 0.030) ** 2) - ((y + 0.040) / 0.052) ** 2),
            np.exp(-(((x - 0.047) / 0.024) ** 2) - ((y - 0.028) / 0.049) ** 2),
        )
        scars *= 0.20 + 0.83 * injury
        ridge *= 0.23 + 0.74 * injury
    tone = np.array(
        (47, 46, 45)
        if role == "roam"
        else (42, 44, 44) if role == "corridor" else (119, 110, 107) if female else (110, 106, 99)
    )
    relief = (lum - 145) * (0.27 if soot else 0.67) + (cloud - 0.5) * 23 + (mottle - 0.5) * 15 + grain
    if role in ("corridor", "mouthless"):
        lips *= 0
    c = (
        tone
        + relief[:, :, None]
        + (ridge * 9 - scars * (34 if soot else 69) - orbit * (17 if soot else 36) - brow * 26)[:, :, None]
    )
    c += lips[:, :, None] * np.array([4, -9, -7])
    underlid = np.exp(-(((abs(x) - 0.033) / 0.020) ** 2) - ((y + 0.012) / 0.008) ** 2) * front
    c -= underlid[:, :, None] * np.array([6, 13, 11])
    c -= front[:, :, None] * np.clip((0.2 - cloud) * 50, 0, 11)[:, :, None]
    if role == "mouthless":
        mid = mouth[1] - eye[1]
        blank = np.exp(-((x / 0.054) ** 6) - ((y - mid - 0.002) / 0.032) ** 6) * front
        plaster = (
            tone + ((cloud - 0.5) * 18 + (mottle - 0.5) * 10 + grain + ridge * 4 - 35 * scars)[:, :, None]
        )
        c = c * (1 - blank[:, :, None]) + plaster * blank[:, :, None]
        lum = lum * (1 - blank) + gaussian_filter(lum, 6) * blank
    return material(
        glb,
        "Fractured ash skin",
        c,
        -0.77 * scars + 0.34 * ridge + 0.025 * (lum - gaussian_filter(lum, 1)) + 0.07 * grain,
        0.76 - 0.30 * scars - 0.09 * np.clip((cloud - 0.60) * 4, 0, 1) - (0.18 if role == "roam" else 0),
        0.94,
    )


def garment(glb, sources, g, role, points, denim=False):
    size = 512
    rgb = sources.image(g.prefix + "_diffuse.png", size).convert("RGB").resize((size, size))
    lum = np.asarray(rgb.convert("L"), float)
    x, y, z = raster(g.uv, g.faces, points, size).transpose(2, 0, 1)
    crack, ridge, mottle, cloud, grain = damage(size, 29)
    top = np.clip((y - 0.94) / 0.09, 0, 1)
    palette = {
        "person": [70, 85, 101],
        "sit": [70, 85, 101],
        "perimeter": [41, 48, 51],
        "roam": [46, 47, 44],
        "patroller": [42, 44, 46],
        "teacher": [58, 60, 58],
        "corridor": [51, 52, 52],
    }
    cloth = np.array(palette[role]) + np.zeros((*x.shape, 3))
    if role in ("person", "sit", "perimeter"):
        pale = np.array([156, 155, 149]) if role != "perimeter" else np.array([151, 149, 136])
        if role != "perimeter":
            line = 1.285 + 0.028 * np.clip((0.17 - abs(x)) / 0.16, 0, 1)
            yoke = np.clip((y - line) / 0.006, 0, 1) * np.clip((0.214 - abs(x)) / 0.014, 0, 1)
            cloth = cloth * (1 - yoke[:, :, None]) + pale * yoke[:, :, None]
            stitch = (
                np.exp(-(((y - line + 0.011) / 0.0032) ** 2))
                + np.exp(-(((y - line - 0.016) / 0.0032) ** 2))
            ) * 0.90
            cloth = cloth * (1 - stitch[:, :, None]) + np.array([60, 70, 76]) * stitch[:, :, None]
        shoulder = 0.20 + 0.033 * np.clip((1.39 - y) / 0.46, 0, 1)
        stripe = np.exp(-(((abs(x) - shoulder) / 0.007) ** 4)) + np.exp(
            -(((abs(x) - shoulder + 0.013) / 0.0042) ** 4)
        )
        stripe = (
            np.clip(stripe, 0, 0.88) * np.clip((y - 0.86) / 0.04, 0, 1) * np.clip((1.42 - y) / 0.05, 0, 1)
        )
        cloth = cloth * (1 - stripe[:, :, None]) + pale * stripe[:, :, None]
    cloth = cloth * top[:, :, None] + np.array([49, 50, 52]) * (1 - top[:, :, None])
    shirt = (
        (
            np.clip((y - 1.345) / 0.033, 0, 1)
            * np.clip((0.073 - abs(x)) / 0.019, 0, 1)
            * np.clip((-z + 0.015) / 0.055, 0, 1)
        )
        if role in ("teacher", "corridor")
        else np.zeros_like(x)
    )
    cloth = cloth * (1 - shirt[:, :, None]) + np.array([154, 150, 134]) * shirt[:, :, None]
    if role == "patroller" or role == "roam":
        shirt *= 0
    local = lum - gaussian_filter(lum, 13)
    if role in ("person", "sit", "perimeter"):
        plain = np.clip((y - 1.008) / 0.05, 0, 1) * np.clip((0.188 - abs(x)) / 0.02, 0, 1)
        local *= 1 - plain
        lum = lum * (1 - plain) + 100 * plain
    fray = np.clip((mottle - 0.59) * 3, 0, 1) * np.clip((cloud - 0.36) * 2, 0, 1)
    weave = 1.35 * np.sin((x * 1.3 + y + z * 0.2) * 2460)
    c = (
        cloth
        + ((lum - 100) * 0.13 + local * 0.22 + (cloud - 0.5) * 20 + fray * 23 + weave + grain)[:, :, None]
    )
    id = material(
        glb,
        "Weathered fabric",
        c,
        grain * 0.056 + local * 0.014 + weave * 0.10 + fray * 0.22,
        0.91 - (0.24 if role == "roam" else 0.08) * cloud,
        0.61,
    )
    return id


def wool(glb, role):
    size = 512
    cy, cx = np.mgrid[:size, :size]
    crack, ridge, speck, cloud, gr = damage(size, 33)
    wear = np.clip((speck - 0.52) * 2.8, 0, 1) * np.clip((cloud - 0.38) * 2.6, 0, 1)
    hem = np.clip((0.17 - (size - cy) / size) / 0.17, 0, 1)
    shaft = 0.6 + 0.4 * np.sin(cx / size * 2 * np.pi * 13 + 0.4 * cy / size)
    weave = 0.65 * np.sin(cx * 1.95) + 0.88 * np.sin(cy * 1.43 + cx * 0.53)
    base = np.array([43, 45, 47] if role == "patroller" else [48, 49, 47])
    v = (cloud - 0.5) * 7 + (speck - 0.5) * 8 + gr + weave + wear * (12 + 12 * hem) + shaft * 4
    idx = material(
        glb,
        "Split wool coat",
        base + v[:, :, None],
        weave * 0.07 + gr * 0.055 + wear * 0.53,
        0.9 - 0.13 * wear,
        0.80,
    )
    glb.doc["materials"][idx]["doubleSided"] = True
    return idx


def gauze(glb):
    n = 384
    y, x = np.mgrid[:n, :n]
    rng = np.random.default_rng(13)
    coarse = (
        np.asarray(as_image(rng.random((22, 18)) * 255).resize((n, n), Image.Resampling.BICUBIC), float)
        / 255
    )
    fibre = (
        np.sin((y + 0.66 * np.sin(x * 0.044)) * 2.95) * 6 + np.sin(x * 0.73 + 0.65 * np.sin(y * 0.078)) * 4
    )
    speck = rng.normal(0, 1.8, (n, n))
    dye = (coarse - 0.5) * 29 + fibre + speck
    c = np.array([89, 87, 80]) + dye[:, :, None]
    idx = material(
        glb, "Frayed linen bandage", c, fibre * 0.071 + speck * 0.055, 0.88 - 0.10 * coarse, 0.81
    )
    glb.doc["materials"][idx]["doubleSided"] = True
    return idx
