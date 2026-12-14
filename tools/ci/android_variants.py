"""Build the Android download choices from a single, verified Gradle export."""
import ctypes
import hashlib
import re
import struct
import zipfile
import zlib

from . import fallback_sources

PROFILES = ("Low", "Normal", "Ultra")
SIGNATURE = re.compile(r"META-INF/(?:[^/]+\.(?:SF|RSA|DSA|EC)|MANIFEST\.MF)", re.I)


class SceneCompressor:
    """Repack Godot RSCC blocks in place in the logical stream, keeping all seek boundaries."""

    def __init__(self):
        # Linux Android builders already ship libzstd. Do not load it for other platforms.
        self.lib = ctypes.CDLL("libzstd.so.1")
        size, ptr = ctypes.c_size_t, ctypes.c_void_p
        for method, params in (("compressBound", [size]), ("decompress", [ptr, size, ptr, size]),
                               ("compress", [ptr, size, ptr, size, ctypes.c_int])):
            function = getattr(self.lib, "ZSTD_" + method)
            function.argtypes = params
            function.restype = size

    def decode(self, data, length):
        buf = ctypes.create_string_buffer(length)
        if self.lib.ZSTD_decompress(buf, length, data, len(data)) != length:
            raise ValueError("Invalid Android scene block")
        return buf.raw

    def encode(self, data):
        buf = ctypes.create_string_buffer(self.lib.ZSTD_compressBound(len(data)))
        length = self.lib.ZSTD_compress(buf, len(buf), data, len(data), 19)
        if length > len(buf):
            raise ValueError("Android scene compression failed")
        return buf[:length]

    def compact(self, data, digest=None):
        """With digest supplied, stream decoded bytes without recompressing them."""
        if not data.startswith(b"RSCC"):
            return data
        if len(data) < 24 or data[-4:] != b"RSCC":
            raise ValueError("Invalid Android scene container")
        mode, block, length = struct.unpack_from("<III", data, 4)
        if mode != 2 or not 0 < block <= 1048576 or length > 512 * 1048576:
            raise ValueError("Unsupported Android scene format")
        count = length // block + 1
        cursor = 16 + count * 4
        if cursor > len(data) - 4:
            raise ValueError("Invalid Android scene table")
        result = bytearray(data[:cursor]) if digest is None else None
        for index in range(count):
            offset = 16 + 4 * index
            size, = struct.unpack_from("<I", data, offset)
            if not size or cursor + size > len(data) - 4:
                raise ValueError("Truncated Android scene block")
            chunk = data[cursor:cursor + size]
            cursor += size
            expected = min(block, length - index * block)
            raw = self.decode(chunk, expected)
            if digest is not None:
                digest.update(raw)
                continue
            if expected:
                candidate = self.encode(raw)
                if len(candidate) < size:
                    if self.decode(candidate, expected) != raw:
                        raise ValueError("Android scene round trip failed")
                    chunk = candidate
            struct.pack_into("<I", result, offset, len(chunk))
            result.extend(chunk)
        if cursor != len(data) - 4:
            raise ValueError("Trailing data in Android scene")
        if digest is not None:
            return
        result.extend(b"RSCC")
        return bytes(result)


def _compression(name, data, stored):
    # Keep seekable imports, media and non-extracted libraries memory mappable.
    if (name == "resources.arsc" or name.endswith((".scn", ".ctex"))
            or stored and name.endswith((".so", ".ogg", ".mp3", ".mp4", ".wav", ".webm"))):
        return zipfile.ZIP_STORED
    if len(data) > 8 and len(zlib.compress(data, 9)) - 6 < len(data):
        return zipfile.ZIP_DEFLATED
    return zipfile.ZIP_STORED


def repack(source, destination, profile, staged=None):
    """Normal keeps the original Gradle policy. Rebuild the other two before signing."""
    if profile not in ("Low", "Ultra") or (profile == "Low") != (staged is not None):
        raise ValueError("Unexpected Android variant or fallback directory")
    compressor = SceneCompressor() if staged else None
    scene_savings = 0
    with zipfile.ZipFile(source) as original, zipfile.ZipFile(destination, "w", allowZip64=False) as output:
        if len(original.namelist()) != len(set(original.namelist())):
            raise ValueError("Duplicate entry in source APK")
        replacements = {}
        if staged:
            replacements = {"assets/" + p.relative_to(staged).as_posix(): p
                            for p in (staged / "assets").rglob("*.glb.source")}
            if not replacements or not replacements.keys() <= set(original.namelist()):
                raise ValueError("Missing recovery models in Android source")
        for entry in original.infolist():
            name = entry.filename
            if SIGNATURE.fullmatch(name):
                continue
            data = replacements[name].read_bytes() if name in replacements else original.read(entry)
            if compressor and name.endswith(".scn") and data.startswith(b"RSCC"):
                before = len(data)
                data = compressor.compact(data)
                scene_savings += before - len(data)
            info = zipfile.ZipInfo(name, entry.date_time)
            info.external_attr = entry.external_attr
            if staged:
                info.compress_type = _compression(name, data, entry.compress_type == zipfile.ZIP_STORED)
            output.writestr(info, data, compresslevel=9)
        if staged:
            for chunk in sorted((staged / "chunks").glob("*.bin")):
                name = f"assets/{fallback_sources.CHUNKS}/{chunk.name}"
                if name in output.NameToInfo:
                    raise ValueError("Duplicate recovery chunk")
                data = chunk.read_bytes()
                output.writestr(zipfile.ZipInfo(name), data, _compression(name, data, False), 9)
    return scene_savings


def logical_digest(archive):
    """Hash every logical path and payload, independent of the APK storage policy."""
    codec = SceneCompressor()
    digest = hashlib.sha256()
    prefix = f"assets/{fallback_sources.CHUNKS}/"
    chunks = {name for name in archive.namelist() if name.startswith(prefix) and not name.endswith("/")}
    referenced = set()

    def read_chunk(name):
        path = prefix + name
        if path not in chunks:
            raise ValueError("Missing APK recovery chunk")
        referenced.add(path)
        return archive.read(path)

    if len(archive.namelist()) != len(set(archive.namelist())):
        raise ValueError("Duplicate APK path")
    for name in sorted(archive.namelist()):
        if SIGNATURE.fullmatch(name) or name in chunks or name.endswith("/"):
            continue
        item = hashlib.sha256()
        with archive.open(name) as stream:
            if name.endswith(".glb.source"):
                item.update(fallback_sources.restore_original(stream.read(), read_chunk))
            elif name.endswith(".scn"):
                data = stream.read()
                if data.startswith(b"RSCC"):
                    codec.compact(data, digest=item)
                else:
                    item.update(data)
            else:
                while part := stream.read(1024 * 1024):
                    item.update(part)
        digest.update(name.encode() + b"\0" + item.digest())
    if referenced != chunks:
        raise ValueError("Unreferenced APK recovery chunk")
    return digest.hexdigest()


def verify_storage(archive, profile):
    compressed = sum(entry.compress_type != zipfile.ZIP_STORED for entry in archive.infolist())
    if (profile == "Ultra") != (compressed == 0):
        raise ValueError(f"Wrong APK compression policy for {profile}")
    return compressed


def verify_set(builds):
    if [item.get("variant") for item in builds] != list(PROFILES):
        raise ValueError("Expected Low, Normal and Ultra Android packages")
    for field in ("signing_certificate_sha256", "base_apk_sha256", "logical_sha256"):
        values = {item.get(field, "") for item in builds}
        if len(values) != 1 or not re.fullmatch("[a-f0-9]{64}", values.pop()):
            raise ValueError(f"Android packages must share one {field}")
    low, normal, ultra = builds
    if not 0 < low["bytes"] < normal["bytes"] < ultra["bytes"]:
        raise ValueError("Android download sizes must increase from Low to Normal to Ultra")
    if not (low.get("shared_fallback_images", {}).get("models_shared", 0) > 0
            and low.get("compressed_entries", 0) > 0 and normal.get("compressed_entries", 0) > 0
            and ultra.get("compressed_entries") == 0):
        raise ValueError("Unexpected compression in the Android package set")
