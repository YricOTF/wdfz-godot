"""Store repeated Android recovery buffer views while preserving the original GLBs."""

from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import struct


MAGIC = b"WDF1"
HEADER = struct.Struct("<4sII")
RECORD = struct.Struct("<II32s")
CHUNKS = "assets/packed_fallback"
# Avoid hundreds of tiny ZIP members and extra file opens on the recovery path.
MIN_BUFFER_BYTES = 4 * 1024
MODEL_DIRS = (
    "assets/campus_q0/scenes", "assets/characters",
    "assets/campus/figures/otherworld", "assets/campus/hands/articulated",
)
ENTRY_PROPS = (
    "assets/campus/props/school_objects.glb", "assets/campus/props/garage_vehicle.glb",
    "assets/campus/hands/gesture_objects.glb",
)


def model_paths(root):
    models = (path for directory in MODEL_DIRS for path in (root / directory).rglob("*.glb"))
    props = (root / prop for prop in ENTRY_PROPS)
    return sorted([*models, *(prop for prop in props if prop.is_file())])


def _spans(data, include_buffers):
    if len(data) < 20:
        raise ValueError("Truncated Android fallback GLB")
    magic, version, total, json_size, kind = struct.unpack_from("<4sIII4s", data)
    json_end = 20 + json_size
    if (magic, version, total, kind) != (b"glTF", 2, len(data), b"JSON") or json_end > len(data):
        raise ValueError("Invalid Android fallback GLB")
    document = json.loads(data[20:json_end])
    views = document.get("bufferViews", [])
    images = {image["bufferView"] for image in document.get("images", []) if "bufferView" in image}
    selected = set(images)
    if include_buffers:
        selected.update(i for i, v in enumerate(views)
                        if v.get("buffer") == 0 and v.get("byteLength", 0) >= MIN_BUFFER_BYTES)
    if not selected:
        return []
    if json_end + 8 > len(data):
        raise ValueError("GLB is missing an embedded buffer")
    size, kind = struct.unpack_from("<I4s", data, json_end)
    binary = json_end + 8
    if kind != b"BIN\x00" or binary + size > len(data):
        raise ValueError("Invalid Android fallback GLB binary chunk")
    spans = {}
    for index in selected:
        if not isinstance(index, int) or not 0 <= index < len(views):
            raise ValueError("GLB image refers to an invalid buffer view")
        view = views[index]
        if view["buffer"] != 0:
            continue
        offset = view.get("byteOffset", 0)
        length = view["byteLength"]
        if not 0 <= offset < offset + length <= size:
            raise ValueError("GLB view falls outside its buffer")
        span = binary + offset, length
        spans[span] = spans.get(span, False) or index in images
    if not include_buffers:
        return sorted((start, size, True) for start, size in spans)
    # Never split overlapping views. Retain original bytes for those ranges,
    # including nested views and partial overlaps across multiple accessors.
    end = 0
    ordered = sorted(spans)
    result = []
    for i, (start, size) in enumerate(ordered):
        if start >= end and (i + 1 == len(ordered) or start + size <= ordered[i + 1][0]):
            result.append((start, size, spans[start, size]))
        end = max(end, start + size)
    return result


def image_spans(data):
    return [(start, size) for start, size, _ in _spans(data, False)]


def encode_original(data, records):
    result = bytearray(HEADER.pack(MAGIC, len(data), len(records)))
    for start, size, digest in records:
        result.extend(RECORD.pack(start, size, digest))
    cursor = 0
    for start, size, _ in records:
        result.extend(data[cursor:start])
        cursor = start + size
    result.extend(data[cursor:])
    return result


def restore_original(data, read_chunk):
    if not data.startswith(MAGIC):
        return data
    if len(data) < HEADER.size:
        raise ValueError("Truncated shared fallback header")
    _, length, count = HEADER.unpack_from(data)
    packed_cursor = HEADER.size + count * RECORD.size
    if not count or packed_cursor > len(data):
        raise ValueError("Invalid shared fallback table")
    result = bytearray()
    for index in range(count):
        start, size, digest = RECORD.unpack_from(data, HEADER.size + index * RECORD.size)
        kept = start - len(result)
        if kept < 0 or not size or start + size > length or packed_cursor + kept > len(data):
            raise ValueError("Invalid shared fallback span")
        result.extend(data[packed_cursor:packed_cursor + kept])
        packed_cursor += kept
        chunk = read_chunk(digest.hex() + ".bin")
        if len(chunk) != size or hashlib.sha256(chunk).digest() != digest:
            raise ValueError("Shared fallback chunk is missing or damaged")
        result.extend(chunk)
    result.extend(data[packed_cursor:])
    if len(result) != length or not result.startswith(b"glTF"):
        raise ValueError("Shared fallback does not restore a GLB")
    return bytes(result)


def _adjacent_buffers(by_path, groups, image_keys):
    """Join views only when every copy has the very same neighbour on both sides."""
    pairs = Counter()
    for records in by_path.values():
        records.sort()
        for (start, size, left), (following, _, right) in zip(records, records[1:]):
            if start + size == following and left not in image_keys and right not in image_keys:
                pairs[left, right] += 1
    return {left for (left, right), count in pairs.items()
            if count == len(groups[left]) == len(groups[right])}


def _join(data, records, linked):
    pending = None
    for start, size, digest in records:
        if digest in linked:
            if pending is None:
                pending = start
        elif pending is None:
            yield start, size, digest
        else:
            end = start + size
            yield pending, end - pending, hashlib.sha256(memoryview(data)[pending:end]).digest()
            pending = None
    if pending is not None:
        raise ValueError("Incomplete shared fallback span")


def stage(root: Path, destination: Path, *, include_buffers=True):
    """Write reversible Low source replacements and their content-addressed chunks."""
    groups = defaultdict(list)
    image_keys = set()
    source_bytes = 0
    for path in model_paths(root):
        data = path.read_bytes()
        source_bytes += len(data)
        for start, size, image in _spans(data, include_buffers):
            digest = hashlib.sha256(memoryview(data)[start:start + size]).digest()
            if image:
                image_keys.add(digest)
            groups[digest].append((path, start, size))
    by_path = defaultdict(list)
    for digest, spans in groups.items():
        if len(spans) < 2:
            continue
        for path, start, size in spans:
            by_path[path].append((start, size, digest))

    linked = _adjacent_buffers(by_path, groups, image_keys)
    chunk_dir = destination / "chunks"
    chunk_dir.mkdir(parents=True)
    chunks = set()
    wrapper_count = wrapper_bytes = replaced_bytes = 0
    for path, records in sorted(by_path.items()):
        if any(start + size > following[0] for (start, size, _), following in zip(records, records[1:])):
            continue
        data = path.read_bytes()
        records = list(_join(data, records, linked))
        encoded = encode_original(data, records)
        for start, size, digest in records:
            if digest in chunks:
                continue
            (chunk_dir / (digest.hex() + ".bin")).write_bytes(data[start:start + size])
            chunks.add(digest)
        if restore_original(encoded, lambda name: (chunk_dir / name).read_bytes()) != data:
            raise ValueError(f"Shared fallback does not match {path.relative_to(root)}")
        target = (destination / path.relative_to(root)).with_suffix(".glb.source")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(encoded)
        wrapper_count += 1
        wrapper_bytes += len(encoded)
        replaced_bytes += len(data)
    shared_bytes = sum(path.stat().st_size for path in chunk_dir.iterdir())
    return {
        "models_shared": wrapper_count,
        "unique_images": len(chunks & image_keys),
        "unique_buffers": len(chunks - image_keys),
        "bytes_before": source_bytes,
        "bytes_after": source_bytes - replaced_bytes + wrapper_bytes + shared_bytes,
    }
