"""Regenerate ForYou's two original, synthetic chat WAVs (stdlib only)."""

from math import exp, pi, sin
from pathlib import Path
from struct import pack
from wave import open as wave_open

RATE = 24_000
RAW = Path(__file__).resolve().parents[1] / "android/app/src/main/res/raw"


def note(t, start, length, frequency, gain, *, fall=0.0):
    age = t - start
    if not 0 <= age < length:
        return 0.0
    attack = min(1.0, age / 0.008)
    release = min(1.0, (length - age) / 0.026)
    envelope = sin(attack * pi / 2) ** 2 * sin(release * pi / 2) ** 2
    phase = 2 * pi * (frequency * age - fall * age**2 / 2)
    return gain * envelope * exp(-3 * age / length) * (
        sin(phase) + 0.12 * exp(-50 * age) * sin(2 * phase)
    )


def write(name, length, mix):
    samples = [round(32767 * mix(i / RATE)) for i in range(round(length * RATE))]
    with wave_open(str(RAW / f"luna_chat_{name}.wav"), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        out.writeframes(pack(f"<{len(samples)}h", *samples))


if __name__ == "__main__":
    RAW.mkdir(parents=True, exist_ok=True)
    write("send", 0.089, lambda t: note(t, 0.0, 0.088, 545, 0.35, fall=2000))
    write(
        "receive",
        0.188,
        lambda t: note(t, 0.0, 0.104, 587.33, 0.28)
        + note(t, 0.064, 0.123, 739.99, 0.31),
    )
