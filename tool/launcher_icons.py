"""Regenerate or verify launcher PNGs from the byte-identical native iOS icon."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
ANDROID = ROOT / "android/app/src/main/res"
MASTER = IOS / "Icon-App-1024x1024@1x.png"
NATIVE_SHA = "99e515f9b30dd6e466034c06fbb6f418f8b115c9ca2c8a73e5f5cabdbe6c63f5"
DENSITIES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def generate(source: Path, check: bool) -> None:
    if hashlib.sha256(source.read_bytes()).hexdigest() != NATIVE_SHA:
        raise SystemExit("The launcher source is not the previously approved native iOS icon.")
    if not shutil.which("magick"):
        raise SystemExit("ImageMagick (magick) is required.")
    variants = {}
    for entry in json.loads((IOS / "Contents.json").read_text())["images"]:
        width = float(entry["size"].split("x")[0])
        size = int(width * int(entry["scale"].rstrip("x")))
        variants[IOS / entry["filename"]] = (size, False)
    for density, size in DENSITIES.items():
        folder = ANDROID / f"mipmap-{density}"
        variants[folder / "ic_launcher.png"] = (size, False)
        variants[folder / "ic_launcher_round.png"] = (size, True)
    with tempfile.TemporaryDirectory(prefix="agent-chat-icons-") as temp:
        output = Path(temp) / "output.png"
        for dest, (size, round_mask) in sorted(variants.items()):
            if dest == MASTER:
                if check:
                    assert dest.read_bytes() == source.read_bytes()
                elif dest.resolve() != source.resolve():
                    shutil.copyfile(source, dest)
                continue
            args = ["magick", str(source), "-colorspace", "sRGB"]
            if round_mask:
                args += [
                    "(", "-size", "1024x1024", "xc:black", "-fill", "white",
                    "-draw", "circle 511.5,511.5 511.5,0.5", ")",
                    "-alpha", "off", "-compose", "CopyOpacity", "-composite",
                ]
            else:
                args += ["-alpha", "off"]
            fmt = "PNG32" if round_mask else "PNG24"
            args += ["-filter", "Lanczos", "-resize", f"{size}x{size}!", "-strip", f"{fmt}:{output}"]
            subprocess.run(args, check=True)
            if check:
                actual_shape = subprocess.check_output(
                    ["magick", "identify", "-format", "%wx%h", str(dest)], text=True
                )
                if actual_shape != f"{size}x{size}":
                    raise SystemExit(f"Unexpected launcher size: {dest.relative_to(ROOT)}")
                result = subprocess.run(
                    ["magick", "compare", "-metric", "AE", str(output), str(dest), "null:"],
                    capture_output=True, text=True,
                )
                if result.returncode != 0:
                    raise SystemExit(f"Launcher pixels differ: {dest.relative_to(ROOT)}")
            else:
                shutil.copyfile(output, dest)
    print(f"{'Verified' if check else 'Generated'} {len(variants)} launcher PNGs.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=MASTER)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    generate(args.source, args.check)
