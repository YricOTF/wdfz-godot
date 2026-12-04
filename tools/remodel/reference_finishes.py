"""Build the 153 approved campus surfaces. No reference-image pixels are read."""
import argparse
import csv
from dataclasses import dataclass
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image

from reference_surface_patterns import Field, PATTERNS

TOOLS = Path(__file__).resolve().parent
OUTPUT = TOOLS.parents[1] / 'assets/campus/finishes'
CUTOUT = {'leaf', 'hedge', 'needles', 'petals'}
NEAR_SURFACES = {'A01','A02','A04','B01','C06','E02','F01','F06','G01','I01','K01','N04','Q01'}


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


def bake(finish, size, output):
    near=finish.id in NEAR_SURFACES
    if near: size *= 2
    pattern = PATTERNS[finish.pattern]
    field = Field(size, (ord(finish.id[0])-65)*100+int(finish.id[1:]))
    surface = pattern(field, finish.pattern)
    base = np.array(tuple(bytes.fromhex(finish.pigment)))
    second = np.array(tuple(bytes.fromhex(finish.secondary)))
    amount = np.clip(surface.accent, 0, 1)[:, :, None]
    rgb = (base + (second-base)*amount)*(1 + surface.lightness[:, :, None])
    if surface.coverage is not None:
        rgb = np.dstack((rgb, np.clip(surface.coverage, 0, 1)*255))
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
    (OUTPUT / 'maps').mkdir(parents=True, exist_ok=True)
    built = [f for f in finishes if not args.only or f.id in args.only]
    for finish in built:
        bake(finish, 256, OUTPUT)
    print(f'{len(built)} finishes written to {OUTPUT}')


if __name__ == '__main__':
    main()
