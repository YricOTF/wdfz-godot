"""Build the campus finishes with color sampled from the approved reference sheets."""
import argparse
import csv
from dataclasses import dataclass
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image, ImageFilter

from campus_variation import STOCK, bake_variation, read_sheets
from reference_surface_patterns import Field, PATTERNS, blend_texture_edges

TOOLS = Path(__file__).resolve().parent
OUTPUT = TOOLS.parents[1] / 'assets/campus/finishes'
CUTOUT = {'leaf', 'hedge', 'needles', 'petals'}
NEAR_SURFACES = {'A01','A02','A04','B01','C06','E02','F01','F06','G01','I01','K01','N04','Q01'}
SINGLE_FACE = {
    'E03', 'E04', 'E05', 'E09', 'H06', 'L09', 'M01', 'M02', 'M03', 'M06',
    'M07', 'M09', 'O03', 'O05', 'P05', 'P06', 'P08',
}
# Broad surfaces repeat across rooms and outdoor tiles. Keep the photographed
# grain but rebuild mortar, boards and other large patterns in material space.
TILED_STOCK = set("""
    A01 A02 A03 A04 A05 A06 A07 A08 A09 B01 B02 B03 B04 B05 B06 B07 B08 B09
    C05 C06 C07 C08 C09 D01 D02 D03 D04 D05 D06 D07 D08 D09 E01 E02 E06 E07 E08
    F01 F02 F03 F04 F05 F06 F07 F08 G01 G02 G03 G04 G05 G06 G07 G08 G09
    I01 I02 I03 I04 I05 I06 I07 I08 I09 J04 J05 J06 J07 J09
    K01 K03 K04 K05 K06 K07 K09 N01 N02 N03 N04 N05 N06 N07 N08
    O01 O02 O04 O07 O09 Q01 Q02 Q03 Q04 Q06 Q07 Q08 Q09
""".split())


@dataclass(frozen=True)
class Finish:
    id: str
    name: str
    pattern: str
    pigment: str
    secondary: str
    roughness: float
    metallic: float
    span_m: float
    relief_mm: float
    opacity: float
    emission: float

    @classmethod
    def read(cls, row):
        return cls(**{key: float(value) if key in ('roughness', 'metallic', 'span_m', 'relief_mm', 'opacity', 'emission')
                      else value for key, value in row.items()})


def write_changed(path, contents):
    if not path.exists() or path.read_bytes() != contents:
        path.write_bytes(contents)


def save_map(path, values, reduce_to=None, gpu_compressed=False):
    if not np.isfinite(values).all():
        raise ValueError(f'Non-finite sample in {path.name}')
    output = BytesIO()
    image = Image.fromarray(np.rint(values.clip(0, 255)).astype('uint8'))
    if reduce_to:
        image = image.resize((reduce_to,reduce_to),Image.Resampling.LANCZOS)
    image.save(output, format='PNG', compress_level=7)
    write_changed(path, output.getvalue())
    # Godot assigns the texture UID on first import. Keep that identity when
    # rebaking, including for finish IDs already used by streamed scenes.
    settings = path.with_suffix(path.suffix + '.import')
    if not settings.exists() and not gpu_compressed:
        return
    normal_map = int(path.stem.endswith('_normal'))
    defaults = ('[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n'
                f'compress/mode=2\ncompress/normal_map={normal_map}\nmipmaps/generate=true\n'
                'detect_3d/compress_to=0\n')
    content = settings.read_text() if settings.exists() else defaults
    content = content.replace('mipmaps/generate=false', 'mipmaps/generate=true')
    if normal_map:
        content = content.replace('compress/normal_map=0', 'compress/normal_map=1')
    if gpu_compressed:
        content = re.sub(r'^compress/mode=\d+', 'compress/mode=2', content, flags=re.MULTILINE)
        content = re.sub(r'^detect_3d/compress_to=\d+', 'detect_3d/compress_to=0', content, flags=re.MULTILINE)
    write_changed(settings, content.encode('utf-8'))


def material_file(finish, cutout, has_orm, near):
    # Normal maps are loaded lazily by ReferenceFinishes on detail tiers only.
    # Base stock also works directly as a material for a low-cost prop.
    id = finish.id
    lines = [
        '[gd_resource type="StandardMaterial3D" format=3]', '',
        f'[ext_resource type="Texture2D" path="res://assets/campus/finishes/maps/{id}.png" id="1"]',
        '', '[resource]', f'resource_name = "WDFZ_REF_{id}"',
        'albedo_texture = ExtResource("1")', f'roughness = {finish.roughness}',
        f'metallic = {finish.metallic}', 'texture_filter = 3',
    ]
    if cutout:
        lines += ['transparency = 2', 'alpha_scissor_threshold = 0.38', 'cull_mode = 2']
    elif finish.opacity < 1:
        lines += ['transparency = 1', f'albedo_color = Color(1, 1, 1, {finish.opacity})', 'cull_mode = 2']
    if finish.emission:
        lines += ['emission_enabled = true', 'emission_texture = ExtResource("1")',
                  'emission = Color(0, 0, 0, 1)', f'emission_energy_multiplier = {finish.emission}']
    if has_orm:
        lines.append('metadata/reference_orm = true')
    if near:
        lines.append('metadata/reference_near_color = true')
    lines += [f'metadata/reference_id = "{id}"', f'metadata/reference_name = "{finish.name}"',
              f'metadata/reference_span_m = {finish.span_m}', f'metadata/reference_relief_mm = {finish.relief_mm}', '']
    return '\n'.join(lines).encode('utf-8')


def orm_map(finish, surface, field):
    # Sample the height field's surrounding horizon. A recessed mortar seam
    # receives less ambient light than the centre of the brick or its rim.
    height=surface.height*finish.relief_mm*.001
    texel=finish.span_m/height.shape[0]
    shadow=np.zeros_like(height)
    for dy,dx in ((1,0),(0,1),(-1,0),(0,-1),(1,1),(-1,1),(-1,-1),(1,-1)):
        horizon=np.zeros_like(height)
        for step in (1,3,7):
            neighbour=np.roll(height,(step*dy,step*dx),(0,1))
            horizon=np.maximum(horizon,(neighbour-height)/(step*texel*np.hypot(dx,dy)))
        shadow+=horizon/np.sqrt(1+horizon*horizon)
    ambient=1-.52*shadow/8
    rough_offset=surface.roughness_offset
    if rough_offset is None: rough_offset=.026*field.mid+.038*(1-ambient)
    rough=np.clip(finish.roughness+rough_offset,.07,1)
    metal=np.clip(finish.metallic*(1-.27*np.clip(surface.accent,0,1)),0,1)
    return np.dstack((ambient,rough,metal))*255


def sample_region(image, coordinates, id):
    if len(coordinates) == 4:
        x0, y0, x1, y1 = coordinates
        if 0 <= x0 < x1 <= image.width and 0 <= y0 < y1 <= image.height:
            return image.crop(coordinates)
    elif len(coordinates) == 8:
        points = zip(coordinates[::2], coordinates[1::2])
        if all(0 <= x < image.width and 0 <= y < image.height for x, y in points):
            # A long, angled surface can be flattened without sampling its surroundings.
            return image.transform((512, 512), Image.Transform.QUAD, coordinates, Image.Resampling.BICUBIC)
    raise ValueError(f'{id} has invalid source coordinates')


def source_regions(directory, approved_views, expected, selected):
    catalog = json.loads((TOOLS / 'reference_image_regions.json').read_text(encoding='utf-8'))
    if sorted(id for sheet in catalog.values() for id in sheet['regions']) != expected:
        raise ValueError('Source regions must cover A01 through Q09 exactly once')
    regions = {}
    for sheet in catalog.values():
        boxes = {id: box for id, box in sheet['regions'].items() if id in selected}
        if not boxes:
            continue
        uses_views = sheet.get('approved_views', False)
        source = approved_views if uses_views else directory
        if source is None:
            raise ValueError(f'Pass --approved-views to build {", ".join(boxes)}')
        path = source / sheet['file']
        contents = path.read_bytes()
        if sha256(contents).hexdigest() != sheet['sha256']:
            raise ValueError(f'{path.name} does not match the approved original')
        with Image.open(BytesIO(contents)) as original:
            image = original.convert('RGBA' if uses_views else 'RGB')
            for id, box in boxes.items():
                region = sample_region(image, box, id)
                if uses_views and region.getchannel('A').getextrema()[0] < 248:
                    raise ValueError(f'{id} intersects the transparent margin in {path.name}')
                regions[id] = region.convert('RGB')
    return regions


def tiled_color(finish, photo, surface):
    pigment = np.array(tuple(bytes.fromhex(finish.pigment)), dtype=np.float32)
    secondary = np.array(tuple(bytes.fromhex(finish.secondary)), dtype=np.float32)
    hue = np.median(photo, axis=(0, 1))
    hue *= pigment.sum() / max(hue.sum(), 1.)
    pigment = .80 * pigment + .20 * hue
    mix = np.clip(surface.accent, 0, 1)[:, :, None]
    paint = pigment + (secondary - pigment) * mix

    # A local luminance ratio keeps pores and scratches from the approved crop.
    # Its low frequencies contain the reference's lamps, cast shadows and glare.
    size = photo.shape[0]
    radius = size / 86.
    border = int(np.ceil(3 * radius))
    luma = photo @ np.array([.2126, .7152, .0722], dtype=np.float32)
    wrapped = np.pad(luma, border, mode='wrap')
    low = Image.fromarray(np.rint(wrapped).astype(np.uint8)).filter(ImageFilter.GaussianBlur(radius))
    local = np.asarray(low, dtype=np.float32)[border:-border, border:-border]
    grain = np.clip((luma - local) / np.maximum(local, 28.), -.18, .18)
    return paint * (1 + surface.lightness[:, :, None] + .34 * grain[:, :, None])


def albedo(finish, region, size, surface):
    rgb = np.array(region.resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32)
    if finish.id not in SINGLE_FACE:
        blend_texture_edges(rgb)
    if finish.id in TILED_STOCK:
        rgb = tiled_color(finish, rgb, surface)
    if surface.coverage is not None:
        return np.dstack((rgb, np.clip(surface.coverage, 0, 1) * 255))
    return rgb


def bake_maps(finish, field, surface, rgb, base_size, output, pbr_size=None, gpu_compressed=False):
    size = rgb.shape[0]
    near = size > base_size
    maps = output / 'maps'
    if near: save_map(maps / (finish.id+'_detail.png'), rgb, gpu_compressed=gpu_compressed)
    save_map(maps / (finish.id+'.png'), rgb, base_size if near else None, gpu_compressed)
    if finish.relief_mm > 0:
        # Differentiation is in metres. At a fixed physical repeat the apparent
        # slope remains the same at another bake resolution. PNGs use OpenGL +Y.
        scale = size * finish.relief_mm / (2000 * finish.span_m)
        dx = (np.roll(surface.height, 1, axis=1) - np.roll(surface.height, -1, axis=1))*scale
        dy = (np.roll(surface.height, -1, axis=0) - np.roll(surface.height, 1, axis=0))*scale
        normal = np.dstack((dx, dy, np.ones_like(dx)))
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        save_map(maps / (finish.id+'_normal.png'), (normal*.5+.5)*255, pbr_size, gpu_compressed)
    has_orm=(finish.opacity>=.99 and finish.relief_mm>=.15 and finish.pattern not in CUTOUT
             and not finish.emission)
    if has_orm:
        save_map(maps / (finish.id+'_orm.png'), orm_map(finish,surface,field), pbr_size, gpu_compressed)
    write_changed(output / (finish.id+'.tres'), material_file(finish,finish.pattern in CUTOUT,has_orm,near))


def bake(finish, region, base_size, output):
    size = base_size * 2 if finish.id in NEAR_SURFACES else base_size
    pattern = PATTERNS[finish.pattern]
    field = Field(size, (ord(finish.id[0])-65)*100+int(finish.id[1:]))
    surface = pattern(field, finish.pattern)
    rgb = albedo(finish, region, size, surface)
    bake_maps(finish, field, surface, rgb, base_size, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--references', type=Path, required=True,
                        help='Root of the approved originals archive, containing materials/')
    parser.add_argument('--approved-views', type=Path,
                        help='Directory containing the three approved transparent PNG sheets')
    parser.add_argument('--variation-sheets', type=Path,
                        help='Directory containing the archived campus material swatches')
    parser.add_argument('--only', nargs='+', help='Limit the bake to these finish IDs')
    args = parser.parse_args()
    with (TOOLS / 'reference_surfaces.csv').open(encoding='utf-8') as stream:
        finishes = [Finish.read(row) for row in csv.DictReader(stream)]
    ids = [entry.id for entry in finishes]
    expected = [f'{group}{i:02}' for group in 'ABCDEFGHIJKLMNOPQ' for i in range(1, 10)]
    if ids != expected:
        raise ValueError('The review catalog must cover A01 through Q09 in sheet order')
    if args.only and not set(args.only).issubset(ids):
        parser.error('Unrecognized finish ID')
    selected = set(args.only or ids)
    varied = selected & STOCK.keys()
    if varied and args.variation_sheets is None:
        parser.error(f'Pass --variation-sheets to bake {", ".join(sorted(varied))}')
    try:
        sources = source_regions(args.references, args.approved_views, expected, selected - varied)
        sheets = read_sheets(args.variation_sheets, varied) if varied else {}
    except (OSError, ValueError) as error:
        parser.error(str(error))
    (OUTPUT / 'maps').mkdir(parents=True, exist_ok=True)
    built = [f for f in finishes if f.id in selected]
    for finish in built:
        if finish.id in varied:
            material, field, surface, rgb = bake_variation(finish, sheets)
            bake_maps(material, field, surface, rgb, 256 if finish.id == "F01" else 768,
                      OUTPUT, pbr_size=512, gpu_compressed=True)
        else:
            bake(finish, sources[finish.id], 256, OUTPUT)
    print(f'{len(built)} finishes written to {OUTPUT}')


if __name__ == '__main__':
    main()
