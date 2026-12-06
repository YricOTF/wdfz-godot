#!/usr/bin/env python3
"""Build and verify a re-signable, unsigned ARM64 iPhoneOS release on macOS."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

from ci import ios_bundle, package_budget
from ci.common import ENGINE, ROOT, check_version, file_digest, run
from export_android import RELEASE_VERSION, RELEASE_VERSION_CODE


def extract_revision(revision, destination, *paths):
    with tempfile.TemporaryFile() as archive:
        subprocess.run(["git", "archive", revision, *paths], cwd=ROOT, stdout=archive, check=True)
        archive.seek(0)
        with tarfile.open(fileobj=archive) as source:
            source.extractall(destination, filter="data")


def stage_project(destination, revision):
    """Export current scenes with the earlier modeled finishes at their usual paths."""
    finishes = "assets/campus/finishes"
    modeled = ios_bundle.MODELED_FINISH_REVISION
    available = subprocess.run(["git", "cat-file", "-e", f"{modeled}:{finishes}"], cwd=ROOT, capture_output=True)
    if available.returncode != 0:
        subprocess.run(["git", "fetch", "--no-tags", "--depth=1", "origin", modeled], cwd=ROOT, check=True)
    extract_revision(revision, destination)
    # The export workspace is private to this build. Replace the entire stock
    # so the newer near-colour maps cannot survive under the same filenames.
    shutil.rmtree(destination / finishes)
    extract_revision(modeled, destination, finishes)
    # SystemFont resolves the OS collection while the theme resource is being
    # loaded. Make both roles self-contained before import serializes the theme.
    fonts = destination / "content/fonts"
    for role, weight in (("interface", 0.0), ("heading", .35)):
        (fonts / f"{role}_font.tres").write_text(
            '[gd_resource type="FontVariation" load_steps=2 format=3]\n\n'
            '[ext_resource type="FontFile" path="res://content/fonts/campus-sc.res" id="sc"]\n\n'
            '[resource]\nbase_font = ExtResource("sc")\n'
            f'variation_embolden = {weight}\n',
            encoding="utf-8",
        )


def main():
    if sys.platform != "darwin":
        sys.exit("iOS export needs macOS, Xcode and the pinned Godot iOS template")
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT):
        sys.exit("An unsigned release requires a clean source tree")
    packages = ROOT / "build/packages"
    packages.mkdir(parents=True, exist_ok=True)
    (ROOT / "build/.gdignore").touch()
    reports = ROOT / "build/reports/ios"
    engine = check_version(reports)
    xcode = run("xcode", ["xcodebuild", "-version"], reports).strip()
    name = f"wdfz-{RELEASE_VERSION}-ios-arm64-unsigned"
    ipa = packages / (name + ".ipa")
    with tempfile.TemporaryDirectory(prefix="wdfz-iphoneos-") as temp:
        directory = Path(temp)
        source = directory / "source"
        stage_project(source, revision)
        # The headless macOS editor otherwise previews system font collections
        # that FreeType cannot open on the runner. The packed checks use real text.
        editor = [ENGINE, "--headless", "--text-driver", "Dummy", "--path", str(source)]
        run("import", [*editor, "--editor", "--import"], reports, cwd=source, timeout=900)
        project = directory / "wdfz.xcodeproj"
        package_budget.clear_report(source, project)
        run("export", [*editor, "--export-release", "iOS Unsigned", str(project)], reports, cwd=source, timeout=900)
        optimization = package_budget.read_report(source, project)
        run("build", ["xcodebuild", "-project", str(project), "-scheme", "wdfz", "-configuration", "Release",
                      "-sdk", "iphoneos", "-destination", "generic/platform=iOS", "-derivedDataPath", str(directory / "Derived"),
                      "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO", "CODE_SIGN_IDENTITY=",
                      "AD_HOC_CODE_SIGNING_ALLOWED=NO", "DEVELOPMENT_TEAM=", "build"], reports, timeout=1200)
        payload = directory / "Payload"
        payload.mkdir()
        app = payload / "wdfz.app"
        shutil.move(directory / "Derived/Build/Products/Release-iphoneos/wdfz.app", app)
        # Apple linkers can add an ad-hoc signature even when Xcode skips its signing phase.
        for path in app.rglob("*"):
            if path.is_file():
                with path.open("rb") as source:
                    magic = source.read(4)
                if magic in ios_bundle.MACH_MAGICS:
                    signature = subprocess.run(["codesign", "-d", str(path)], capture_output=True)
                    if signature.returncode == 0:
                        subprocess.run(["codesign", "--remove-signature", str(path)], check=True)
        archive = directory / ipa.name
        subprocess.run(["/usr/bin/zip", "-qry", str(archive), "Payload"], cwd=directory, check=True)
        ios_bundle.inspect_ipa(archive, RELEASE_VERSION, RELEASE_VERSION_CODE)
        host_frame = ios_bundle.verify_packed_renderer(archive, reports, probe_mac=True)
        shutil.move(archive, ipa)
    digest = file_digest(ipa)
    info = {"passed": True, "revision": revision, "working_tree_dirty": False, "engine": engine, "xcode": xcode,
            "version": RELEASE_VERSION, "build_number": RELEASE_VERSION_CODE, "package": ios_bundle.BUNDLE_ID,
            "platform": "ios", "sdk": "iphoneos", "architecture": "arm64", "minimum_os": ios_bundle.MINIMUM_OS,
            "release": True, "signed": False, "runtime_verified": False,
            "rendering_driver": "metal", "rendering_method": "mobile", "vulkan_fallback": False,
            "packed_renderer_verified": True, "macos_metal_frame_verified": host_frame,
            "modeled_finishes_revision": ios_bundle.MODELED_FINISH_REVISION, "package_optimization": optimization,
            "file": ipa.name, "bytes": ipa.stat().st_size, "sha256": digest}
    (packages / (name + ".build.json")).write_text(json.dumps(info, indent=2) + "\n")
    ipa.with_suffix(".ipa.sha256").write_text(f"{digest}  {ipa.name}\n")
    print(f"Verified unsigned device IPA: {ipa.name}", flush=True)


if __name__ == "__main__":
    main()
