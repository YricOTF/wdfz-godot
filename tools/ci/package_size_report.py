#!/usr/bin/env python3
"""Audit actual ZIP/APK/IPA bytes and the layout of Godot PCK resources."""

import argparse
from collections import defaultdict
from dataclasses import asdict, dataclass
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import struct
import sys
import tempfile
import zipfile


MIB = 1024 * 1024
BLOCK = MIB
ZIP_LOCAL_HEADER = struct.Struct("<4s5H3I2H")
PCK_HEADER = struct.Struct("<4s5IQ")
PCK_ENTRY = struct.Struct("<QQ16sI")
CTEX_HEADER = struct.Struct("<4sIII20xIHHII")
CTEX_ENCODINGS = ("image", "png", "webp", "basis_universal")
# Godot 4 Image::Format is serialized in the raw image header.
IMAGE_FORMATS = (
    "L8", "LA8", "R8", "RG8", "RGB8", "RGBA8", "RGBA4444", "RGB565",
    "RF", "RGF", "RGBF", "RGBAF", "RH", "RGH", "RGBH", "RGBAH", "RGBE9995",
    "DXT1", "DXT3", "DXT5", "RGTC_R", "RGTC_RG", "BPTC_RGBA", "BPTC_RGBF", "BPTC_RGBFU",
    "ETC", "ETC2_R11", "ETC2_R11S", "ETC2_RG11", "ETC2_RG11S", "ETC2_RGB8", "ETC2_RGBA8",
    "ETC2_RGB8A1", "ETC2_RA_AS_RG", "DXT5_RA_AS_RG", "ASTC_4x4", "ASTC_4x4_HDR", "ASTC_8x8",
    "ASTC_8x8_HDR", "R16", "RG16", "RGB16", "RGBA16", "R16I", "RG16I", "RGB16I", "RGBA16I",
)
IMPORT_PATH = re.compile(r'^path(?:\.(\w+))?="res://([^"\n]+)"$', re.MULTILINE)
IMPORT_PROPERTY = re.compile(r'^(type|uid|importer)="([^"\n]+)"$', re.MULTILINE)
TIER_PATH = re.compile(r"(?:^|/)(?:campus_q([0-9]+)(?:/|$)|campus/(?:resident/out_|[^/]+/q)([0-9]+)(?:[./]|$))")


@dataclass(frozen=True)
class Entry:
    path: str
    content_bytes: int
    stored_bytes: int
    sha256: str
    method: str
    crc32: str | None = None
    texture: dict | None = None


def read_exact(stream, count):
    data = stream.read(count)
    if len(data) != count:
        raise ValueError("Truncated package record")
    return data


def resource_path(path):
    return path.removeprefix("res://")


def category(path):
    if "/terracotta/" in "/" + path or PurePosixPath(path).name == "libterracotta.so":
        return "cooperation"
    if path.endswith((".so", ".dll", ".dylib")) or PurePosixPath(path).name in {"wdfz", "wdfz.exe", "wdfz.x86_64"}:
        return "native_binaries"
    if path.endswith(".pck"):
        return "godot_pack"
    if path.endswith(".source") or "/packed_fallback/" in "/" + path:
        return "original_model_fallback"
    if "/resident/" in path:
        return "resident_exterior"
    if path.endswith(".scn"):
        return "godot_scenes"
    if path.endswith(".ctex"):
        return "godot_textures"
    if "/ui/" in "/" + path:
        return "interface"
    if path.endswith((".ogg", ".oggvorbisstr", ".wav", ".mp3", ".sample")) or "/audio/" in "/" + path:
        return "audio"
    if "/fonts/" in "/" + path or path.endswith((".ttf", ".otf", ".fontdata")):
        return "fonts"
    return "other"


def quality_tier(path):
    match = TIER_PATH.search(path)
    if match:
        return "Q" + (match.group(1) or match.group(2))
    if "/assets/campus/scenes/" in "/" + path:
        return "Q2"
    return "shared_or_other"


def totals(entries):
    return {
        "entries": len(entries),
        "content_bytes": sum(entry.content_bytes for entry in entries),
        "stored_bytes": sum(entry.stored_bytes for entry in entries),
    }


def group_totals(entries, key):
    groups = defaultdict(list)
    for entry in entries:
        groups[key(entry.path)].append(entry)
    return {name: totals(groups[name]) for name in sorted(groups)}


def summary(entries, imports, prefix=""):
    paths = {entry.path: entry for entry in entries}
    hashes = defaultdict(list)
    for entry in entries:
        if entry.content_bytes:
            hashes[entry.sha256].append(entry)
    repeated = []
    for digest, copies in hashes.items():
        if len(copies) > 1:
            repeated.append({
                "sha256": digest,
                "paths": sorted(entry.path for entry in copies),
                "content_bytes": copies[0].content_bytes,
                "repeated_stored_bytes": sum(entry.stored_bytes for entry in copies) - min(entry.stored_bytes for entry in copies),
            })
    repeated.sort(key=lambda row: (-row["repeated_stored_bytes"], row["paths"][0]))
    for record in imports.values():
        for target in record["targets"]:
            payload = paths.get(prefix + target["resource"])
            target["present"] = payload is not None
            if payload is not None:
                target.update(sha256=payload.sha256, stored_bytes=payload.stored_bytes)
    textures = [entry for entry in entries if entry.path.endswith(".ctex")]
    optimized_scenes = [entry for entry in entries if entry.path.endswith(".glb.packed.scn")]
    shared_textures = [entry for entry in textures if "/packed_textures/" in entry.path]
    exteriors = [entry for entry in entries if "/campus/resident/" in entry.path and entry.path.endswith(".scn")]
    return {
        **totals(entries),
        "categories": group_totals(entries, category),
        "directories": group_totals(entries, lambda path: "/".join(path.removeprefix(prefix).split("/")[:-1][:3]) or "."),
        "extensions": group_totals(entries, lambda path: PurePosixPath(path).suffix or "(none)"),
        "quality_tiers": group_totals(entries, quality_tier),
        "largest": [asdict(entry) for entry in sorted(entries, key=lambda entry: (-entry.stored_bytes, entry.path))[:50]],
        "stored_bytes_by_path": {entry.path: entry.stored_bytes for entry in sorted(entries, key=lambda entry: entry.path)},
        "exact_duplicate_groups": len(repeated),
        "repeated_stored_bytes": sum(row["repeated_stored_bytes"] for row in repeated),
        "largest_exact_duplicate_groups": repeated[:50],
        "imports": {name: record["targets"] for name, record in imports.items()},
        "import_metadata": {
            name: {key: value for key, value in record.items() if key != "targets"}
            for name, record in imports.items()
        },
        "unresolved_import_targets": sum(
            not target["present"] for record in imports.values() for target in record["targets"]
        ),
        "texture_headers": {
            entry.path: {**entry.texture, "sha256": entry.sha256, "stored_bytes": entry.stored_bytes}
            for entry in textures if entry.texture is not None
        },
        "unrecognized_texture_headers": sorted(entry.path for entry in textures if entry.texture is None),
        "optimizer_payload": {
            "scenes": len(optimized_scenes),
            "scene_bytes_after": sum(entry.content_bytes for entry in optimized_scenes),
            "unique_textures": len(shared_textures),
            "texture_bytes_after": sum(entry.content_bytes for entry in shared_textures),
            "exterior_bytes": sum(entry.content_bytes for entry in exteriors),
        },
    }


def import_record(path, data):
    text = data.decode("utf-8").rstrip("\0")
    return {
        "source_path": path.rsplit(".", 1)[0],
        **dict(IMPORT_PROPERTY.findall(text)),
        "targets": [
            {"format": variant or "default", "resource": target}
            for variant, target in IMPORT_PATH.findall(text)
        ],
    }


def texture_header(data):
    if len(data) < CTEX_HEADER.size:
        return None
    magic, version, width, height, encoding, image_width, image_height, mipmaps, image_format = CTEX_HEADER.unpack_from(data)
    if magic != b"GST2" or version not in (0, 1) or encoding >= len(CTEX_ENCODINGS):
        return None
    return {
        "version": version,
        "display_size": [width, height],
        "image_size": [image_width, image_height],
        "extra_mipmaps": mipmaps,
        "encoding": CTEX_ENCODINGS[encoding],
        "declared_image_format": IMAGE_FORMATS[image_format] if image_format < len(IMAGE_FORMATS) else image_format,
    }


def inspect_pck(stream, size):
    magic, version, major, minor, patch, flags, base = PCK_HEADER.unpack(read_exact(stream, PCK_HEADER.size))
    if magic != b"GDPC" or version not in {2, 3, 4} or flags & ~2:
        raise ValueError("Expected a standalone, unencrypted Godot PCK")
    directory = 96 if version == 2 else struct.unpack("<Q", read_exact(stream, 8))[0]
    if base > size or not PCK_HEADER.size <= directory <= size - 4:
        raise ValueError("Godot PCK directory or file base is outside the container")
    data_end = size if version == 2 else directory
    directory_end = base if version == 2 else size
    stream.seek(directory)
    count = struct.unpack("<I", read_exact(stream, 4))[0]
    if count > (directory_end - directory - 4) // (4 + PCK_ENTRY.size):
        raise ValueError("Godot PCK directory count exceeds available bytes")
    files = {}
    for _ in range(count):
        path_size = struct.unpack("<I", read_exact(stream, 4))[0]
        if not 0 < path_size <= directory_end - stream.tell() - PCK_ENTRY.size:
            raise ValueError("Invalid Godot PCK path size")
        name = resource_path(read_exact(stream, path_size).rstrip(b"\0").decode("utf-8"))
        offset, content, checksum, file_flags = PCK_ENTRY.unpack(read_exact(stream, PCK_ENTRY.size))
        if not name or "\0" in name or name in files or base + offset + content > data_end or file_flags:
            raise ValueError(f"Invalid, duplicate or unsupported Godot PCK entry {name!r}")
        files[name] = (base + offset, content, checksum)
    end_of_table = stream.tell()
    if base < (end_of_table if version == 2 else PCK_HEADER.size) or base > data_end:
        raise ValueError("Godot PCK payload overlaps its header or directory")
    entries = []
    imports = {}
    end = base
    for name, (offset, content, checksum) in sorted(files.items(), key=lambda pair: pair[1][:2]):
        if content and offset < end:
            raise ValueError(f"Overlapping data in Godot PCK entry {name!r}")
        end = max(end, offset + content)
        stream.seek(offset)
        sha = hashlib.sha256()
        md5 = hashlib.md5(usedforsecurity=False)
        is_import = name.endswith((".import", ".remap"))
        if is_import and content > BLOCK:
            raise ValueError(f"Oversized Godot import record {name!r}")
        remaining = content
        texture = None
        while remaining:
            data = read_exact(stream, min(BLOCK, remaining))
            sha.update(data)
            md5.update(data)
            if remaining == content and name.endswith(".ctex"):
                texture = texture_header(data)
            if is_import:
                imports[name] = import_record(name, data)
            remaining -= len(data)
        if md5.digest() != checksum:
            raise ValueError(f"Invalid content checksum in Godot PCK entry {name!r}")
        entries.append(Entry(name, content, content, sha.hexdigest(), "pck", texture=texture))
    report = summary(entries, imports)
    return {
        "format": "pck",
        "pck_version": version,
        "engine": f"{major}.{minor}.{patch}",
        "container_bytes": size,
        "overhead_bytes": size - report["stored_bytes"],
        **report,
    }


def apk_signature_bytes(stream, directory):
    if directory < 24:
        return 0
    stream.seek(directory - 24)
    size, magic = struct.unpack("<Q16s", read_exact(stream, 24))
    if magic != b"APK Sig Block 42":
        return 0
    if not 24 <= size <= directory - 8:
        raise ValueError("APK signing block ends outside its container")
    stream.seek(directory - size - 8)
    if struct.unpack("<Q", read_exact(stream, 8))[0] != size:
        raise ValueError("APK signing block size records disagree")
    return size + 8


def inspect_zip(path, size):
    entries = []
    imports = {}
    packs = {}
    is_apk = path.suffix.lower() == ".apk"
    prefix = "assets/" if is_apk else ""
    local_headers = 0
    local_extras = 0
    gaps = 0
    end = 0
    seen = set()
    with zipfile.ZipFile(path) as archive, path.open("rb") as raw:
        directory = archive.start_dir
        signing = apk_signature_bytes(raw, directory) if is_apk else 0
        for info in sorted(archive.infolist(), key=lambda row: row.header_offset):
            name = info.filename
            if not name or name != info.orig_filename or name in seen:
                raise ValueError(f"Invalid or duplicate ZIP path {name!r}")
            seen.add(name)
            if info.header_offset < end:
                raise ValueError(f"Overlapping ZIP entry {name!r}")
            raw.seek(info.header_offset)
            header = ZIP_LOCAL_HEADER.unpack(read_exact(raw, ZIP_LOCAL_HEADER.size))
            name_bytes, extra_bytes = header[-2:]
            start = info.header_offset + ZIP_LOCAL_HEADER.size + name_bytes + extra_bytes
            gaps += info.header_offset - end
            end = start + info.compress_size
            if header[0] != b"PK\x03\x04" or end > directory - signing:
                raise ValueError(f"ZIP payload is out of bounds for {name!r}")
            local_headers += ZIP_LOCAL_HEADER.size + name_bytes + extra_bytes
            local_extras += extra_bytes
            texture = None
            with archive.open(info) as payload:
                digest = hashlib.sha256()
                if name.endswith(".pck"):
                    with tempfile.TemporaryFile(prefix="wdfz-audit-pck-") as pack:
                        for data in iter(lambda: payload.read(BLOCK), b""):
                            digest.update(data)
                            pack.write(data)
                        pack.seek(0)
                        packs[name] = inspect_pck(pack, info.file_size)
                        packs[name]["sha256"] = digest.hexdigest()
                elif name.startswith(prefix) and name.endswith((".remap", ".import")):
                    if info.file_size > BLOCK:
                        raise ValueError(f"Oversized Godot import record {name!r}")
                    data = payload.read()
                    digest.update(data)
                    source_path = name.removeprefix(prefix)
                    imports[source_path] = import_record(source_path, data)
                else:
                    if name.endswith(".ctex"):
                        header = payload.read(CTEX_HEADER.size)
                        digest.update(header)
                        texture = texture_header(header)
                    for data in iter(lambda: payload.read(BLOCK), b""):
                        digest.update(data)
            entries.append(Entry(name, info.file_size, info.compress_size, digest.hexdigest(),
                                 str(info.compress_type), f"{info.CRC:08x}", texture))
        gaps += directory - signing - end
    report = summary(entries, imports, prefix)
    directory_bytes = size - directory
    overhead = local_headers + gaps + signing + directory_bytes
    if size != report["stored_bytes"] + overhead or gaps < 0:
        raise ValueError("ZIP byte accounting does not balance")
    return {
        "format": path.suffix.lower().lstrip("."),
        "container_bytes": size,
        "overhead_bytes": overhead,
        "local_headers_bytes": local_headers,
        "local_extra_bytes_in_headers": local_extras,
        "gaps_and_descriptors_bytes": gaps,
        "apk_signing_block_bytes": signing,
        "central_directory_and_footer_bytes": directory_bytes,
        "nested_packs": packs,
        **report,
    }


def audit_package(path, build=None):
    size = path.stat().st_size
    with path.open("rb") as stream:
        checksum = hashlib.file_digest(stream, "sha256").hexdigest()
        stream.seek(0)
        report = inspect_pck(stream, size) if path.suffix.lower() == ".pck" else inspect_zip(path, size)
    if build is not None and (build.get("bytes") != size or build.get("sha256") != checksum):
        raise ValueError("Archive size or SHA-256 does not match its build metadata")
    report.update(file=path.name, sha256=checksum)
    if build is not None:
        report["build"] = {key: build[key] for key in (
            "revision", "engine", "platform", "abi", "architecture", "debug", "release", "signed", "version",
            "modeled_finishes_revision", "package_optimization", "variant", "signing_certificate_sha256", "logical_sha256",
        ) if key in build}
        declared = build.get("package_optimization", {})
        bundles = report.get("nested_packs") or {path.name: report}
        report["optimizer_comparison"] = {
            name: {
                key: {"build": declared[key], "package": measured}
                for key, measured in bundle["optimizer_payload"].items() if key in declared
            }
            for name, bundle in bundles.items()
        }
    return report


def comparison_key(report):
    build = report.get("build", {})
    kind = report.get("format")
    platform = build.get("platform") or {"apk": "android", "ipa": "ios"}.get(kind)
    release = build.get("release")
    if not isinstance(release, bool) and isinstance(build.get("debug"), bool):
        release = not build["debug"]
    if not platform or not build.get("engine") or not isinstance(release, bool):
        raise ValueError("A byte comparison needs the platform, engine and Debug/Release metadata for both packages")
    return (kind, platform, release, build["engine"], build.get("abi") or build.get("architecture"),
            build.get("signed"), build.get("variant"), build.get("signing_certificate_sha256"))


def growth_budget(baseline_bytes, delta_bytes):
    if type(baseline_bytes) is not int or baseline_bytes <= 0:
        raise ValueError("A growth budget needs a positive baseline size")
    warning = max(5 * MIB, baseline_bytes // 100)
    blocking = max(15 * MIB, baseline_bytes * 3 // 100)
    if delta_bytes > blocking:
        status = "blocked"
    elif delta_bytes > warning:
        status = "warning"
    else:
        status = "within"
    return {"status": status, "warning_bytes": warning, "blocking_bytes": blocking}


def compare_packages(baseline, candidate):
    if comparison_key(baseline) != comparison_key(candidate):
        raise ValueError("Byte comparisons require the same platform, engine, architecture, signing and build class")
    old_paths = baseline.get("stored_bytes_by_path")
    new_paths = candidate.get("stored_bytes_by_path")
    largest = []
    if old_paths is not None and new_paths is not None:
        for path in old_paths.keys() | new_paths.keys():
            before = old_paths.get(path, 0)
            after = new_paths.get(path, 0)
            if before != after:
                largest.append({"path": path, "baseline_bytes": before, "candidate_bytes": after, "delta_bytes": after - before})
        largest.sort(key=lambda row: (-abs(row["delta_bytes"]), row["path"]))
    old_categories = baseline["categories"]
    new_categories = candidate["categories"]
    delta = candidate["container_bytes"] - baseline["container_bytes"]
    return {
        "baseline_sha256": baseline["sha256"],
        "candidate_sha256": candidate["sha256"],
        "baseline_bytes": baseline["container_bytes"],
        "candidate_bytes": candidate["container_bytes"],
        "delta_bytes": delta,
        "growth_budget": growth_budget(baseline["container_bytes"], delta),
        "overhead_delta_bytes": candidate["overhead_bytes"] - baseline["overhead_bytes"],
        "category_delta_bytes": {
            category: new_categories.get(category, {}).get("stored_bytes", 0) - old_categories.get(category, {}).get("stored_bytes", 0)
            for category in sorted(old_categories.keys() | new_categories.keys())
        },
        "largest_path_changes": largest[:50],
        "complete_path_inventory": old_paths is not None and new_paths is not None,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("--build-info", type=Path, help="verify size and SHA-256 against the build JSON")
    parser.add_argument("--compare", type=Path, help="compare with an audited package of the same build class")
    parser.add_argument("--enforce-growth-budget", action="store_true", help="fail when the same-class comparison exceeds its blocking threshold")
    args = parser.parse_args()
    if args.enforce_growth_budget and not args.compare:
        parser.error("--enforce-growth-budget requires --compare")
    build = json.loads(args.build_info.read_text(encoding="utf-8")) if args.build_info else None
    report = audit_package(args.package, build)
    if args.compare:
        baseline = json.loads(args.compare.read_text(encoding="utf-8"))
        report["comparison"] = compare_packages(baseline, report)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    if args.enforce_growth_budget and report["comparison"]["growth_budget"]["status"] == "blocked":
        sys.exit("Candidate exceeds the package growth budget")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, zipfile.BadZipFile) as error:
        sys.exit(str(error))
