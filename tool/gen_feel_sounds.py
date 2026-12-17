#!/usr/bin/env python3
"""Generate ultra-compact, crisp synthesized UI micro-sound WAVs under assets/sounds/."""
import math
import os
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")


def synth_tones(notes, gain=0.28):
    """notes: list of (start_s, dur_s, freq_start, freq_end, amp)"""
    total_s = max(s + d for s, d, _, _, _ in notes) + 0.02
    n = int(total_s * SAMPLE_RATE)
    buf = [0.0] * n
    for start_s, dur_s, f0, f1, amp in notes:
        i0 = int(start_s * SAMPLE_RATE)
        length = max(1, int(dur_s * SAMPLE_RATE))
        phase = 0.0
        for k in range(length):
            idx = i0 + k
            if idx >= n:
                break
            t = k / length
            freq = f0 + (f1 - f0) * t
            phase += 2.0 * math.pi * freq / SAMPLE_RATE
            env = math.sin(math.pi * t) ** 1.4
            buf[idx] += math.sin(phase) * env * amp * gain
    return buf


def write_wav(name, samples):
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, f"{name}.wav")
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        raw = b"".join(
            struct.pack("<h", max(-32767, min(32767, int(s * 32767))))
            for s in samples
        )
        wf.writeframes(raw)


CUES = {
    "send": [(0.0, 0.055, 520, 740, 0.9)],
    "done": [(0.0, 0.075, 523.25, 523.25, 0.7), (0.065, 0.12, 783.99, 783.99, 1.0)],
    "approval": [(0.0, 0.06, 620, 620, 0.9), (0.11, 0.06, 620, 620, 0.9)],
    "question": [(0.0, 0.06, 540, 540, 0.8), (0.10, 0.08, 720, 820, 0.9)],
    "error": [(0.0, 0.06, 420, 360, 0.9), (0.08, 0.08, 300, 220, 0.9)],
    "switch_on": [(0.0, 0.035, 620, 880, 0.75)],
    "switch_off": [(0.0, 0.035, 720, 480, 0.65)],
    "mic_on": [(0.0, 0.045, 580, 780, 0.8), (0.05, 0.055, 820, 980, 0.85)],
    "mic_off": [(0.0, 0.045, 880, 680, 0.8), (0.05, 0.055, 640, 480, 0.75)],
    "stopped": [(0.0, 0.06, 440, 310, 0.7)],
    "launch": [
        (0.0, 0.11, 392.0, 392.0, 0.65),
        (0.08, 0.13, 523.25, 523.25, 0.8),
        (0.17, 0.18, 659.25, 659.25, 0.9),
    ],
}

if __name__ == "__main__":
    for cue, notes in CUES.items():
        write_wav(cue, synth_tones(notes))
    print(f"Generated {len(CUES)} sound cues in {OUT_DIR}")
