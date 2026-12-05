"""Build the campus finishes with color sampled from the approved reference sheets."""
import argparse
import csv
from dataclasses import dataclass
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path

import numpy as np
from PIL import Image

from reference_surface_patterns import Field, PATTERNS

TOOLS = Path(__file__).resolve().parent
OUTPUT = TOOLS.parents[1] / 'assets/campus/finishes'
CUTOUT = {'leaf', 'hedge', 'needles', 'petals'}
NEAR_SURFACES = {'A01','A02','A04','B01','C06','E02','F01','F06','G01','I01','K01','N04','Q01'}
SINGLE_FACE = {
    'E03', 'E04', 'E05', 'E09', 'H06', 'L09', 'M01', 'M02', 'M03', 'M06',
    'M07', 'M09', 'O03', 'O05', 'P05', 'P06', 'P08',
}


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


def save_map(path, values, reduce_to=None):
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
    if settings.exists():
        content = settings.read_text().replace('mipmaps/generate=false', 'mipmaps/generate=true')
        if path.stem.endswith('_normal'):
            content = content.replace('compress/normal_map=0', 'compress/normal_map=1')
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


def albedo(finish, region, size, coverage):
    rgb = np.array(region.resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32)
    if finish.id not in SINGLE_FACE:
        # Crossfade only the outer strip so repeats join without a hard edge.
        width = size // 12
        weight = (.25 * (1 + np.cos(np.linspace(0, np.pi, width))))[:, None, None]
        for rows in (rgb, rgb.transpose(1, 0, 2)):
            start, end = rows[:width], rows[-1:-width-1:-1]
            shift = (end - start) * weight
            start += shift
            end -= shift
    if coverage is not None:
        # The existing opacity/aperture mask still defines the visible shape.
        return np.dstack((rgb, np.clip(coverage, 0, 1) * 255))
    return rgb


def bake(finish, region, size, output):
    near=finish.id in NEAR_SURFACES
    if near: size *= 2
    pattern = PATTERNS[finish.pattern]
    field = Field(size, (ord(finish.id[0])-65)*100+int(finish.id[1:]))
    surface = pattern(field, finish.pattern)
    rgb = albedo(finish, region, size, surface.coverage)
    maps = output / 'maps'
    if near: save_map(maps / (finish.id+'_detail.png'), rgb)
    save_map(maps / (finish.id+'.png'), rgb, 256 if near else None)
    if finish.relief_mm > 0:
        # Differentiation is in metres. At a fixed physical repeat the apparent
        # slope remains the same at another bake resolution. PNGs use OpenGL +Y.
        scale = size * finish.relief_mm / (2000 * finish.span_m)
        dx = (np.roll(surface.height, 1, axis=1) - np.roll(surface.height, -1, axis=1))*scale
        dy = (np.roll(surface.height, -1, axis=0) - np.roll(surface.height, 1, axis=0))*scale
        normal = np.dstack((dx, dy, np.ones_like(dx)))
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        save_map(maps / (finish.id+'_normal.png'), (normal*.5+.5)*255)
    has_orm=(finish.opacity>=.99 and finish.relief_mm>=.15 and finish.pattern not in CUTOUT
             and not finish.emission)
    if has_orm:
        save_map(maps / (finish.id+'_orm.png'), orm_map(finish,surface,field))
    write_changed(output / (finish.id+'.tres'), material_file(finish,finish.pattern in CUTOUT,has_orm,near))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--references', type=Path, required=True,
                        help='Root of the approved originals archive, containing materials/')
    parser.add_argument('--approved-views', type=Path,
                        help='Directory containing the three approved transparent PNG sheets')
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
    try:
        sources = source_regions(args.references, args.approved_views, expected, selected)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    (OUTPUT / 'maps').mkdir(parents=True, exist_ok=True)
    built = [f for f in finishes if f.id in selected]
    for finish in built:
        bake(finish, sources[finish.id], 256, OUTPUT)
    print(f'{len(built)} finishes written to {OUTPUT}')


if __name__ == '__main__':
    main()
