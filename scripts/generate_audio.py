"""Generate the three seamless, deterministic ambient tracks shipped with Daymark."""

from array import array
from pathlib import Path
import random
import wave

output = Path(__file__).resolve().parent.parent / "assets" / "audio"
output.mkdir(exist_ok=True, parents=True)
rate, length, fade = 16000, 80000, 1600
randomizer = random.Random(412552)

for name in ("white", "pink", "brown"):
    low, mid, slow = 0.0, 0.0, 0.0
    stream = []
    for _ in range(length + fade):
        white = randomizer.uniform(-1.0, 1.0)
        low = 0.992 * low + 0.008 * white
        mid = 0.88 * mid + 0.12 * white
        slow = 0.9992 * slow + 0.0008 * white
        value = {"white": white, "pink": 0.18 * white + 0.56 * mid + low, "brown": low + 1.5 * slow}[name]
        stream.append(value)

    for index in range(fade):
        mix = index / fade
        stream[index] = stream[index] * mix + stream[length + index] * (1 - mix)
    stream = stream[:length]
    peak = max(abs(value) for value in stream)
    samples = array("h", (round(value / peak * 9500) for value in stream))
    with wave.open(str(output / f"{name}.wav"), "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(rate)
        audio.writeframes(samples.tobytes())
