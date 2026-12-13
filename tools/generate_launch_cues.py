"""Generate four dry count-in tones, each shorter than a countdown beat."""
from math import pi, sin
from pathlib import Path
import struct
import wave

RATE = 24000
DEST = Path(__file__).resolve().parents[1] / "Hot Wheels v Human" / "Resources" / "Audio"

for name, frequency, duration in [
    ("three", 440, 0.145), ("two", 523.25, 0.145), ("one", 659.25, 0.145), ("go", 880, 0.255)
]:
    samples = bytearray()
    for i in range(round(duration * RATE)):
        t = i / RATE
        envelope = min(1, t / .008, (duration - t) / .052)
        signal = sin(2 * pi * frequency * t) + 0.19 * sin(4 * pi * frequency * t)
        if name == "go":
            signal += .16 * sin(3 * pi * frequency * t)
        samples += struct.pack("<h", round(6200 * envelope * signal))
    with wave.open(str(DEST / ("launch_cue_" + name + ".wav")), "wb") as target:
        target.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        target.writeframes(samples)
