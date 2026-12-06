"""Bake a larger, randomly arranged patch from the campus material photographs."""
from dataclasses import dataclass, replace
from hashlib import sha256
from pathlib import Path

import numpy as np
from PIL import Image

from reference_surface_patterns import Field, Surface, blend_texture_edges, fade


@dataclass(frozen=True)
class Stock:
    sheet: str
    cells: tuple
    repeats: int
    relief_mm: float
    courses: tuple = ()


# Bricks retain their authored course width, height and bond. The repeat now
# contains hundreds of independently sampled faces instead of the old 12–48.
STOCK = {
    "A01": Stock("brick-and-wood", (0, 1, 2), 8, 6.0, (4, 12, .5)),
    "A04": Stock("plaster", (0, 1, 2), 6, .9),
    "A06": Stock("plaster", (3, 4, 5), 10, .65),
    "B02": Stock("paving", (3, 4, 5), 8, 2.8, (3, 3, 0)),
    "D01": Stock("paving", (0, 1, 2), 8, 4.0, (4, 7, .5)),
    "D03": Stock("asphalt-and-soil", (0, 1, 2), 12, 1.6),
    "E01": Stock("grass", (0, 1, 2, 3), 16, 2.4),
    "E06": Stock("asphalt-and-soil", (3, 4, 5), 16, 3.2),
    "F01": Stock("brick-and-wood", (3, 4, 5), 1, .45),
}
SHEETS = {
    "grass": (2, 2, "ad9a29b2f29139a13ecdeefb8582fe42e6d84d1532114ca05d7fd338c34383cd"),
    "paving": (3, 2, "12601fcc7829f4d42f5de8a28ec64f469acf9ee03945da3363e29c3c651c655a"),
    "brick-and-wood": (3, 2, "61e0f340f6d7b72f4a9301b60d517692acea5900566590f03b8169eccee72e1c"),
    "asphalt-and-soil": (3, 2, "2bc706be5bad48b76c1ae5c93c7e043d2efdbc2b964c128df7868ba9a8ae801f"),
    "plaster": (3, 2, "afd742aecf758eaeee6825c3111af7d77976b0537d7c163292062675fe3c30d8"),
}
PHOTO_SIZE = 256
LUMA = np.float32([.2126, .7152, .0722])


def read_sheets(directory: Path, ids):
    sheets = {}
    for name in sorted({STOCK[id].sheet for id in ids}):
        cols, rows, digest = SHEETS[name]
        path = directory / f"{name}.png"
        if sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"{path.name} does not match the archived source")
        with Image.open(path) as image:
            source = image.convert("RGB")
            cell_width = source.width / cols
            cell_height = source.height / rows
            samples = []
            for row in range(rows):
                for col in range(cols):
                    # The photo sheets have slightly irregular divisions. Crop
                    # inside each swatch so the other stock never enters it.
                    bounds = (
                        round((col + .06) * cell_width), round((row + .06) * cell_height),
                        round((col + .94) * cell_width), round((row + .94) * cell_height),
                    )
                    sample = source.crop(bounds).resize((PHOTO_SIZE, PHOTO_SIZE), Image.Resampling.LANCZOS)
                    samples.append(np.asarray(sample, dtype=np.float32))
            sheets[name] = samples
    return sheets


def palette(finish, swatches):
    pigment = np.float32(list(bytes.fromhex(finish.pigment)))
    result = np.stack(swatches)
    medians = np.median(result, axis=(1, 2))
    common = np.median(medians, axis=0)
    # Keep the original campus palette while preserving the differences between
    # specimens. Limiting the largest median shifts avoids a checkerboard.
    target = pigment * .72 + common * .28
    result += (target - common + .48 * (common - medians))[:, None, None, :]
    return result


def sample(photos, sheet, u, v):
    size = photos.shape[1]
    x, y = u * size - .5, v * size - .5
    ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = (x - ix)[..., None], (y - iy)[..., None]
    a = photos[sheet, iy % size, ix % size] * (1 - fx) + photos[sheet, iy % size, (ix + 1) % size] * fx
    b = photos[sheet, (iy + 1) % size, ix % size] * (1 - fx) + photos[sheet, (iy + 1) % size, (ix + 1) % size] * fx
    return a * (1 - fy) + b * fy


def blended_photos(field, photos, columns, rows, repeats, directional):
    """Pick photos and offsets independently at irregularly spaced lattice points."""
    patches = field.rng.random((rows, columns, 5), dtype=np.float32)
    # Warp the transitions, with periodic noise so the larger field wraps.
    u = field.u * columns + .36 * field.noise(columns, rows)
    v = field.v * rows + .36 * field.noise(columns, rows)
    ix, iy = np.floor(u).astype(int), np.floor(v).astype(int)
    fx, fy = fade(0, 1, u - ix), fade(0, 1, v - iy)
    color = np.zeros((*u.shape, 3), dtype=np.float32)
    total = np.zeros(u.shape, dtype=np.float32)
    for x, y, weight in ((0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)),
                         (0, 1, (1 - fx) * fy), (1, 1, fx * fy)):
        patch = patches[(iy + y) % rows, (ix + x) % columns]
        atlas = (patch[..., 0] * len(photos)).astype(int)
        sx = field.u * repeats
        sy = field.v * repeats
        if not directional:
            sx, sy = np.where(patch[..., 3] > .5, sx, sy), np.where(patch[..., 3] > .5, sy, sx)
        # Use the same phase wherever a patch is read. Overlap weights are
        # shared at each boundary, so there is no per-square cutoff.
        sx = np.where(patch[..., 4] > .5, sx, -sx) + patch[..., 1]
        sy = sy + patch[..., 2]
        weight = weight ** 2
        color += sample(photos, atlas, sx, sy) * weight[..., None]
        total += weight
    return color / total[..., None]


def masonry(finish, stock, field, photos):
    across, courses, stagger = stock.courses
    nx, ny = across * stock.repeats, courses * stock.repeats
    y = field.v * ny
    row = y.astype(int)
    x = field.u * nx + row % 2 * stagger
    col = x.astype(int)
    u, v = x - col, y - row
    tiles = field.rng.random((ny, nx, 6), dtype=np.float32)
    tile = tiles[row, col % nx]
    atlas = (tile[..., 0] * len(photos)).astype(int)
    # Draw a different subregion of the source for every piece. Sample within
    # the photograph, not across a border onto a neighbouring swatch.
    scale = .55 + .35 * tile[..., 1]
    sx = tile[..., 2] * (1 - scale) + np.where(tile[..., 4] < .5, u, 1 - u) * scale
    sy = tile[..., 3] * (1 - scale) + v * scale
    face = sample(photos, atlas, sx, sy)
    mottling = .035 if finish.id == "B02" else .065
    tint = (tile[..., 5] - .5) * (2 * mottling)
    face *= (1 + tint + .035 * field.noise(5, 6))[..., None]

    # Distances are metres, so the same narrow grout lines survive a longer
    # repeat. All rows use the same bond even across the larger field's border.
    dx = np.minimum(u, 1 - u) * finish.span_m / nx
    dy = np.minimum(v, 1 - v) * finish.span_m / ny
    edge = np.minimum(dx, dy)
    grit = .0009 * field.fine
    joint_width = .0048 if finish.id == "B02" else .006
    rim = fade(.0015, joint_width, edge + grit)
    mortar = np.float32(list(bytes.fromhex(finish.secondary))) * (1 + .10 * field.mid[..., None])
    color = mortar + (face - mortar) * rim[..., None]
    height = rim * (.88 + .10 * field.grit) + .06 * field.fine
    roughness = .045 * (1 - rim) - .03 * field.mid + .022 * tint / mottling
    return color, Surface(height, np.zeros_like(height), 1 - rim, roughness_offset=roughness)


def bake_variation(finish, sheets):
    stock = STOCK[finish.id]
    finish = replace(finish, span_m=round(finish.span_m * stock.repeats, 4), relief_mm=stock.relief_mm)
    size = 512 if finish.id == "F01" else 1024
    field = Field(size, int.from_bytes(finish.id.encode(), "big"))
    photos = palette(finish, [sheets[stock.sheet][index] for index in stock.cells])
    if stock.courses:
        rgb, surface = masonry(finish, stock, field, photos)
    else:
        for photo in photos:
            blend_texture_edges(photo)
        if stock.repeats > 1:
            rgb = blended_photos(field, photos, stock.repeats - 1, stock.repeats + 1, stock.repeats, False)
            mottling = .09 if finish.pattern in ("grass", "soil") else .045
            rgb *= (1 + mottling * field.noise(6, 5) + .03 * field.mid)[..., None]
        else:
            rgb = blended_photos(field, photos, 2, 3, 1, True)
        intensity = rgb @ LUMA
        # Relief follows the fine photographed grain. Broad changes in colour
        # stay in albedo instead of becoming a raised or wet-looking patch.
        mean = sum(np.roll(intensity, offset, axis=axis) for axis in (0, 1) for offset in (-2, 2)) * .25
        height = np.clip((intensity - mean) / 65., -.45, .45)
        surface = Surface(height, np.zeros_like(height), np.zeros_like(height),
                          roughness_offset=.032 * field.mid)
    return finish, field, surface, rgb
