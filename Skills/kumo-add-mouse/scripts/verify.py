#!/usr/bin/env python3
"""Use the shipping importer and projector without installing a model or enabling input."""
import argparse
import json
import subprocess
from pathlib import Path


def unique(pairs):
    out = {}
    for key, value in pairs:
        if key in out:
            raise ValueError(f"Repeated JSON property: {key!r}")
        out[key] = value
    return out


def executable(path):
    if path:
        return path.expanduser().resolve()
    desktop = Path.home() / "Desktop" / "Kumo"
    locations = [desktop / "Kumo.app/Contents/MacOS/Kumo",
                 Path("/Applications/Kumo.app/Contents/MacOS/Kumo"),
                 desktop / ".build/release/Kumo",
                 desktop / ".build/debug/Kumo"]
    for binary in locations:
        if binary.is_file():
            return binary
    raise SystemExit("Pass --binary with the path to the Kumo executable.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("profile", type=Path)
    parser.add_argument("--binary", type=Path)
    parser.add_argument("--views", type=Path, help="New or empty directory for five PNG files")
    opts = parser.parse_args()
    profile = opts.profile.expanduser().resolve(strict=True)
    if profile.stat().st_size > 12 * 1024 * 1024:
        parser.error("Profile exceeds the 12 MiB size limit.")
    try:
        doc = json.loads(profile.read_text(encoding="utf-8"), object_pairs_hook=unique)
        if not isinstance(doc, dict):
            parser.error("Expected a JSON object.")
    except (ValueError, RecursionError) as exc:
        parser.error(str(exc))
    binary = executable(opts.binary)
    subprocess.run([binary, "--validate-profile", profile], check=True, timeout=45)
    if not opts.views:
        return
    dest = opts.views.expanduser().resolve()
    dest.mkdir(parents=True, exist_ok=True)
    if any(dest.iterdir()):
        parser.error("View directory must be empty.")
    for pose in ("iso", "top", "left", "right", "bottom"):
        image = dest / (pose + ".png")
        subprocess.run([binary, "--snapshot", image, "--profile", profile, "--pose", pose],
                       check=True, timeout=45)
        with image.open("rb") as stream:
            if stream.read(8) != b"\x89PNG\r\n\x1a\n":
                raise SystemExit(f"Invalid image: {image}")
    print("Five previews:", dest)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as exc:
        raise SystemExit(exc.returncode) from None
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise SystemExit(str(exc)) from None
