"""Rebuild the bundled key recordings. Run manually with Python 3, NumPy and ffmpeg.

The input directory needs red-config.json, red-sound.ogg and the corresponding
brown files. Download config.json and sound.ogg from each cherrymx-<color>-abs
folder at the revision in Sources/Kumo/KeySounds/Notice.txt and prefix the color.
This is not a build step. Playback and normal builds are entirely offline.
"""

import hashlib
import io
import json
import plistlib
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
DEST = Path(__file__).resolve().parents[2] / "Sources/Kumo/KeySounds"
INPUTS = {
    "red-sound.ogg": "330f91fc14f5a5232594f17058f02603ea67226fafd362fcf94e90463dbdcb40",
    "red-config.json": "d5fbd9b5a38961fbc68d11cb9724eda971b051a9e291cdec4983391c24648df1",
    "brown-sound.ogg": "1a77001c5741aff8102c967ba7b8f42d40771506f185174ff40d0de78a265385",
    "brown-config.json": "41385c5d6d635cf42c73b81c1257452eb63cb29d610e4f1035946dcfe912129b",
}


def key_id(name):
    aliases = {"Escape": "Esc", "ContextMenu": "Menu", "BracketLeft": "LeftBracket",
               "BracketRight": "RightBracket"}
    return aliases.get(name, name.removeprefix("Key").removeprefix("Arrow").replace("Numpad", "Pad"))


def frame(ms):
    return round(ms * RATE / 1000)


def extract(source, start, end, release):
    # Keep the approach and the natural tail on both sides of the impact.
    clip = source[frame(start):frame(end)]
    peak = int(np.argmax(np.abs(clip)))
    lead = 14 if release else 23
    clip = clip[max(0, peak - frame(lead)):peak + frame(85)].copy()
    # Level from the strongest 10 ms, not from a single transient. Retain some
    # of the original variation across keys and keep the return stroke softer.
    n = frame(10)
    energy = np.cumsum(np.r_[0.0, clip * clip])
    rms = np.sqrt(np.max(energy[n:] - energy[:-n]) / n)
    target = 0.052 if release else 0.097
    gain = min((target / rms) ** 0.83, 0.79 / np.max(np.abs(clip)), 5.0)
    clip *= gain
    for edge, ms in ((clip, 0.65), (clip[::-1], 9)):
        length = min(frame(ms), len(edge) // 3)
        edge[:length] *= np.sin(np.linspace(0, np.pi / 2, length)) ** 2
    out = io.BytesIO()
    with wave.open(out, "wb") as pcm:
        pcm.setparams((1, 2, RATE, 0, "NONE", ""))
        pcm.writeframes(np.rint(clip * 32767).astype("<i2").tobytes())
    return out.getvalue()


def prepare(directory, color):
    config = json.loads((directory / f"{color}-config.json").read_bytes())
    audio = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(directory / f"{color}-sound.ogg"),
        "-af", "pan=mono|c0=0.5*c0+0.5*c1,highpass=f=65", "-ar", str(RATE), "-f", "f32le", "-",
    ])
    source = np.frombuffer(audio, "<f4").astype(np.float64)
    bank = {}
    for key, value in config["definitions"].items():
        (start, mid), (_, stop) = value["timing"]
        # The Red F4 interval straddles the F3 downstroke. Reuse the complete
        # pair. The left bracket's real release is just past its annotated end.
        if color == "red" and key == "F4":
            (start, mid), (_, stop) = config["definitions"]["F3"]["timing"]
        if color == "red" and key == "BracketLeft":
            mid, stop = 24166, 24260
        bank[key_id(key)] = {
            "down": extract(source, start - 8, mid, False),
            "up": extract(source, mid, stop + 32, True),
        }
    if len(bank) != 104:
        raise ValueError("Expected all 104 ANSI keys")
    with (DEST / f"{color}.plist").open("wb") as f:
        plistlib.dump(bank, f, fmt=plistlib.FMT_BINARY)


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    for filename, digest in INPUTS.items():
        if hashlib.sha256((directory / filename).read_bytes()).hexdigest() != digest:
            raise ValueError(f"Unexpected recording revision: {filename}")
    for color in ("red", "brown"):
        prepare(directory, color)
