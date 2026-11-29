#!/usr/bin/env python3
"""Synthesises Unibrow's own notch sounds: short and quiet, made here so no licence is needed.

    scripts/make_sounds.py            # writes Resources/Sounds/{Pop,Chime,Drop,HUD,PowerUp}.caf

Reproducible and offline: numpy for the samples, macOS `afconvert` for the CAF container (16-bit PCM, mono, 44.1 kHz).
Run after changing a recipe below, then commit the files.
"""

import pathlib
import subprocess
import sys
import tempfile
import wave

import numpy as np

RATE = 44_100
# Peak level of every sound, well below full scale: a cue, not an alarm (≈ -9 dBFS).
PEAK = 0.35
# Longest sound allowed (seconds); the notch never plays anything longer.
MAX_SECONDS = 0.5


def _time(seconds: float) -> np.ndarray:
    return np.arange(int(RATE * seconds)) / RATE


def _envelope(t: np.ndarray, attack: float, decay: float) -> np.ndarray:
    """A fast linear attack and an exponential decay with time constant `decay`."""
    rise = np.clip(t / attack, 0, 1)
    return rise * np.exp(-np.maximum(t - attack, 0) / decay)


def _sweep(t: np.ndarray, start: float, end: float, duration: float) -> np.ndarray:
    """Phase of a sine whose frequency glides exponentially from `start` to `end` Hz over `duration`."""
    k = np.log(end / start) / duration
    return 2 * np.pi * start * (np.expm1(k * t) / k)


def pop() -> np.ndarray:
    """A soft bubble pop: a sine gliding down an octave in 70 ms."""
    t = _time(0.11)
    phase = _sweep(t, 1000, 520, 0.07)
    return (np.sin(phase) + 0.15 * np.sin(2 * phase)) * _envelope(t, 0.003, 0.025)


def chime() -> np.ndarray:
    """Two small bells a fifth apart ("ting-ting"): C6 then G6, a few soft partials each."""
    t = _time(0.32)
    out = np.zeros_like(t)
    for start, freq in ((0.0, 1046.5), (0.09, 1568.0)):
        local = t - start
        on = local >= 0
        tone = sum(a * np.sin(2 * np.pi * freq * m * local) for m, a in ((1, 1.0), (2, 0.25), (3, 0.08)))
        out += np.where(on, tone * _envelope(np.maximum(local, 0), 0.002, 0.06), 0)
    return out


def drop() -> np.ndarray:
    """A water drop: a short sine rising quickly, the sound of a drop hitting water."""
    t = _time(0.09)
    return np.sin(_sweep(t, 500, 1500, 0.04)) * _envelope(t, 0.001, 0.018)


def _at(total: float, start: float, signal: np.ndarray) -> np.ndarray:
    """`signal` placed at `start` seconds in a silent buffer `total` seconds long."""
    out = np.zeros(int(RATE * total))
    i = int(RATE * start)
    n = min(len(signal), len(out) - i)
    out[i : i + n] += signal[:n]
    return out


def hud() -> np.ndarray:
    """A bright HUD ping with a shimmering tail."""
    t = _time(0.35)
    ping = np.sin(2 * np.pi * 2400 * t) * (0.7 + 0.3 * np.sin(2 * np.pi * 37 * t)) * _envelope(t, 0.002, 0.08)
    return ping + 0.3 * np.sin(2 * np.pi * 3600 * t) * _envelope(t, 0.001, 0.03)


def power_up() -> np.ndarray:
    """A low hum swelling into a high ping, like a reactor powering up."""
    t = _time(0.45)
    swell = np.clip(t / 0.25, 0, 1) * np.exp(-np.maximum(t - 0.25, 0) / 0.05)
    hum = (np.sin(2 * np.pi * 110 * t) + 0.5 * np.sin(2 * np.pi * 220 * t)) * swell
    tail = _time(0.23)
    return 0.6 * hum + _at(0.45, 0.22, np.sin(2 * np.pi * 1760 * tail) * _envelope(tail, 0.002, 0.06))


SOUNDS = {"Pop": pop, "Chime": chime, "Drop": drop, "HUD": hud, "PowerUp": power_up}


def finish(samples: np.ndarray) -> np.ndarray:
    """Fades the last 5 ms out (no click) and scales the peak to ``PEAK``."""
    fade = min(len(samples), int(RATE * 0.005))
    samples = samples.copy()
    samples[-fade:] *= np.linspace(1, 0, fade)
    return samples / np.max(np.abs(samples)) * PEAK


def write_caf(samples: np.ndarray, path: pathlib.Path) -> None:
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
    with tempfile.TemporaryDirectory() as work:
        wav = pathlib.Path(work) / "sound.wav"
        with wave.open(str(wav), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(pcm.tobytes())
        subprocess.run(["afconvert", "-f", "caff", "-d", "LEI16", str(wav), str(path)], check=True)


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    folder = root / "Resources" / "Sounds"
    folder.mkdir(exist_ok=True)
    for name, recipe in SOUNDS.items():
        write_caf(finish(recipe()), folder / f"{name}.caf")
        print(f"Wrote {folder / name}.caf")
    return 0


if __name__ == "__main__":
    sys.exit(main())
