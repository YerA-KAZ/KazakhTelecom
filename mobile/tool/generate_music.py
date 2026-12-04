"""Generate the original, seamless game music. Uses only Python's standard library."""
from pathlib import Path
import math
import random
import struct
import wave

RATE = 22050
BEAT = 60 / 112
LENGTH = BEAT * 32
samples = [0.0] * round(RATE * LENGTH)
rng = random.Random(20261204)
def hz(midi):
    return 440 * 2 ** ((midi - 69) / 12)
def note(start, length, midi, gain, kind='bell'):
    frequency = hz(midi)
    for i in range(round(length * RATE)):
        t = i / RATE
        envelope = min(1, t / .008) * min(1, (length - t) / .025)
        angle = math.tau * frequency * t
        if kind == 'bass':
            value = math.sin(angle) + .15 * math.sin(angle * 2)
            envelope *= math.exp(-t * 3)
        else:
            value = math.sin(angle) + .24 * math.sin(angle * 2) + .08 * math.sin(angle * 3)
            envelope *= math.exp(-t * 5)
        samples[(round(start * RATE) + i) % len(samples)] += value * envelope * gain
def drum(start, kick):
    duration = .14 if kick else .045
    for i in range(round(duration * RATE)):
        t = i / RATE
        value = math.sin(math.tau * (65 * t + 4 * (1 - math.exp(-t * 20)))) if kick else rng.uniform(-1, 1)
        samples[(round(start * RATE) + i) % len(samples)] += value * math.exp(-t * (30 if kick else 90)) * (.12 if kick else .035)

chords = [(48, 52, 55), (45, 48, 52), (41, 45, 48), (43, 47, 50)] * 2
melodies = [
    [72, 76, 79, 76, 74, 76, 79, 76],
    [69, 72, 76, 72, 71, 72, 76, 72],
    [69, 72, 77, 76, 72, 69, 72, 76],
    [71, 74, 79, 77, 74, 71, 74, 79],
    [76, 79, 84, 79, 76, 74, 72, 76],
    [72, 76, 81, 76, 72, 71, 69, 72],
    [72, 77, 81, 77, 76, 72, 69, 72],
    [71, 74, 79, 74, 77, 76, 74, 71],
]
for bar, chord in enumerate(chords):
    for step, midi in enumerate(melodies[bar]):
        note((bar * 4 + step / 2) * BEAT, BEAT * .47, midi, .105)
    for beat in range(4):
        start = (bar * 4 + beat) * BEAT
        note(start, BEAT * .85, chord[0], .16, 'bass')
        note(start + BEAT / 2, BEAT * .45, chord[(beat % 2) + 1] + 12, .045)
        drum(start, beat % 2 == 0)
        drum(start + BEAT / 2, False)
peak = max(abs(value) for value in samples)
audio = bytearray()
for i, value in enumerate(samples):
    # A tiny boundary fade also avoids a click on native players' loop boundary.
    edge = min(1, i / 110, (len(samples) - 1 - i) / 110)
    audio.extend(struct.pack('<h', round(value / peak * .7 * edge * 32767)))
output = Path(__file__).resolve().parents[1] / 'assets/audio/hunter_theme.wav'
output.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(output), 'wb') as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes(audio)
print(f'Generated {output.name}: {len(samples)/RATE:.2f}s, {len(audio)} PCM bytes')
