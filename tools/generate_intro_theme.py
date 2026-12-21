#!/usr/bin/env python3
"""Generate the original Knightbound title/intro theme.

An original calm, nostalgic ambient composition written for this
game: slow sparse piano-like notes, gentle synth arpeggios, warm
pads and spacious generated reverb/delay over a slow Bm9 - Gmaj7 -
Dmaj7 - Aadd9 progression. No drums. It is NOT based on, and does
not reproduce, any existing track or melody.

The theme is a binary audio file, so it cannot travel through the
text-only GitHub snapshot push; this script is the committed source.
Run it to (re)create assets/audio/intro_theme.ogg (and a WAV master
next to it) before exporting:

    python3 tools/generate_intro_theme.py

Requires numpy; uses ffmpeg for OGG encoding when available.
The game loads the theme through AudioManager's replaceable slot
(res://assets/audio/intro_theme.ogg) with loop + fade in/out under
the Music volume setting.
"""

import math
import os
import subprocess
import sys
import wave

import numpy as np

SAMPLE_RATE = 44100
DURATION = 64.0  # seconds, loopable: 2 cycles of 4 chords x 8 s
CHORD_SECONDS = 8.0

# Original progression: Bm9 - Gmaj7 - Dmaj7 - Aadd9 (frequencies in Hz).
# Each entry: (root, pad voicing, arpeggio pool)
CHORDS = [
    (61.74, [123.47, 185.0, 293.66, 369.99], [246.94, 293.66, 369.99, 440.0, 493.88]),
    (49.0, [98.0, 146.83, 246.94, 369.99], [196.0, 246.94, 293.66, 369.99, 493.88]),
    (73.42, [146.83, 220.0, 277.18, 369.99], [293.66, 369.99, 440.0, 554.37, 587.33]),
    (55.0, [110.0, 164.81, 246.94, 329.63], [220.0, 277.18, 329.63, 440.0, 493.88]),
]

# Original sparse piano melody: (start_second_in_cycle, freq, velocity).
# One 32 s cycle, played twice with the second pass an octave-coloured
# variation handled by velocity/pan changes in the renderer.
MELODY = [
    (1.0, 493.88, 0.80), (3.5, 440.0, 0.55), (5.0, 369.99, 0.70),
    (9.0, 493.88, 0.75), (11.5, 587.33, 0.60), (13.0, 493.88, 0.65),
    (17.0, 554.37, 0.80), (19.5, 440.0, 0.55), (21.0, 369.99, 0.68),
    (25.0, 329.63, 0.72), (27.5, 440.0, 0.58), (29.0, 493.88, 0.66),
    (30.5, 369.99, 0.45),
]
# Gentle synth arpeggio pattern per chord (indices into arpeggio pool,
# -1 = rest), one note every 2 seconds, offset from the piano.
ARP_PATTERN = [0, -1, 2, 1, 3, -1, 2, 4, 1, -1, 3, 2, 4, -1, 2, 1]


def piano_note(freq, seconds=4.5):
    """Additive piano-like tone: bright attack, long exponential decay."""
    t = np.arange(int(seconds * SAMPLE_RATE)) / SAMPLE_RATE
    tone = np.zeros_like(t)
    harmonics = [(1, 1.0, 1.9), (2, 0.55, 2.8), (3, 0.28, 4.2),
                 (4, 0.14, 6.0), (5, 0.07, 8.0), (6, 0.035, 11.0)]
    for multiple, amp, decay in harmonics:
        # Slight inharmonicity, like real piano strings.
        f = freq * multiple * (1.0 + 0.0004 * multiple * multiple)
        tone += amp * np.sin(2 * np.pi * f * t) * np.exp(-decay * t / 2.2)
    # Hammer noise tick.
    rng = np.random.default_rng(int(freq * 10))
    tick_len = int(0.012 * SAMPLE_RATE)
    tone[:tick_len] += rng.standard_normal(tick_len) * 0.12 \
        * np.exp(-np.arange(tick_len) / (0.004 * SAMPLE_RATE))
    attack = np.minimum(1.0, t / 0.004)
    return tone * attack


def synth_pluck(freq, seconds=3.0):
    """Soft triangle-ish synth arpeggio note with slow attack."""
    t = np.arange(int(seconds * SAMPLE_RATE)) / SAMPLE_RATE
    tone = (np.sin(2 * np.pi * freq * t) * 0.8
            + np.sin(2 * np.pi * freq * 2 * t) * 0.22
            + np.sin(2 * np.pi * freq * 3 * t) * 0.06)
    env = np.minimum(1.0, t / 0.03) * np.exp(-1.15 * t)
    return tone * env


def pad_chord(freqs, seconds):
    """Warm detuned pad with slow swell in/out for chord crossfades."""
    t = np.arange(int(seconds * SAMPLE_RATE)) / SAMPLE_RATE
    tone = np.zeros_like(t)
    for freq in freqs:
        for detune in (-0.0016, 0.0, 0.0016):
            f = freq * (1.0 + detune)
            tone += np.sin(2 * np.pi * f * t) * 0.33
            tone += np.sin(2 * np.pi * f * 2 * t) * 0.07
    swell = np.sin(np.pi * np.clip(t / seconds, 0.0, 1.0)) ** 1.4
    return tone * swell / max(1, len(freqs))


def add_stereo(buffer, mono, start_seconds, gain, pan=0.0):
    """Add a mono voice into the stereo buffer with wrap-around so
    reverb tails and late notes wrap into the loop start."""
    start = int(start_seconds * SAMPLE_RATE)
    left_gain = gain * math.cos((pan + 1.0) * math.pi / 4.0)
    right_gain = gain * math.sin((pan + 1.0) * math.pi / 4.0)
    n = buffer.shape[0]
    idx = (start + np.arange(len(mono))) % n
    buffer[idx, 0] += mono * left_gain
    buffer[idx, 1] += mono * right_gain


def reverb(buffer, wet=0.38, decay_seconds=3.8):
    """Spacious generated reverb: FFT convolution with a stereo
    exponential-decay noise impulse, wrapped for a seamless loop."""
    ir_len = int(decay_seconds * SAMPLE_RATE)
    t = np.arange(ir_len) / SAMPLE_RATE
    rng = np.random.default_rng(20261221)
    out = np.zeros_like(buffer)
    for channel in range(2):
        ir = rng.standard_normal(ir_len) * np.exp(-3.2 * t / decay_seconds)
        # Darken the tail with a simple moving average.
        kernel = np.ones(24) / 24.0
        ir = np.convolve(ir, kernel, mode="same")
        size = buffer.shape[0] + ir_len
        wet_signal = np.fft.irfft(
            np.fft.rfft(buffer[:, channel], size)
            * np.fft.rfft(ir, size), size)
        # Wrap the tail back to the start: seamless loop.
        wrapped = wet_signal[:buffer.shape[0]].copy()
        wrapped[:ir_len] += wet_signal[buffer.shape[0]:buffer.shape[0] + ir_len]
        out[:, channel] = wrapped
    peak = np.max(np.abs(out)) or 1.0
    return buffer * (1.0 - wet * 0.55) + out / peak * wet * 0.9


def delay_echo(buffer, delay_seconds=0.75, feedback=0.34, wet=0.22):
    """Dotted-feel stereo delay, wrapped for the loop."""
    delay = int(delay_seconds * SAMPLE_RATE)
    out = buffer.copy()
    echo = np.roll(buffer, delay, axis=0) * feedback
    echo = np.roll(echo, delay // 3, axis=0) * 0.7 + echo * 0.6
    out[:, 0] += echo[:, 1] * wet
    out[:, 1] += echo[:, 0] * wet
    return out


def render():
    total = int(DURATION * SAMPLE_RATE)
    buffer = np.zeros((total, 2))
    cycles = int(DURATION // (CHORD_SECONDS * len(CHORDS)))
    for cycle in range(cycles):
        cycle_start = cycle * CHORD_SECONDS * len(CHORDS)
        # Pads + sub roots, overlapping into the next chord.
        for chord_index, (root, pad_freqs, _arp) in enumerate(CHORDS):
            start = cycle_start + chord_index * CHORD_SECONDS
            add_stereo(buffer, pad_chord(pad_freqs, CHORD_SECONDS + 2.5),
                       start, 0.34, pan=0.0)
            add_stereo(buffer, synth_pluck(root, 6.0), start, 0.20, pan=0.0)
            add_stereo(buffer, synth_pluck(root * 2, 5.0), start + 0.02,
                       0.07, pan=0.0)
        # Sparse piano melody (second cycle slightly softer/wider).
        for start, freq, velocity in MELODY:
            pan = -0.18 if cycle == 0 else 0.18
            gain = 0.5 * velocity * (1.0 if cycle == 0 else 0.88)
            add_stereo(buffer, piano_note(freq), cycle_start + start,
                       gain, pan=pan)
        # Gentle synth arpeggios, one note every 2 s.
        for step, pool_index in enumerate(ARP_PATTERN):
            if pool_index < 0:
                continue
            chord_index = (step * 2) // int(CHORD_SECONDS) % len(CHORDS)
            pool = CHORDS[chord_index][2]
            freq = pool[pool_index % len(pool)]
            pan = 0.35 if step % 2 == 0 else -0.35
            add_stereo(buffer, synth_pluck(freq),
                       cycle_start + step * 2.0 + 0.5, 0.11, pan=pan)
    buffer = delay_echo(buffer)
    buffer = reverb(buffer)
    # Gentle fade at the very start so first play isn't abrupt; the
    # loop seam itself is already continuous via wrap-around tails.
    peak = np.max(np.abs(buffer))
    buffer = buffer / peak * 0.89  # -1 dBFS ceiling, no clipping
    return buffer


def write_wav(path, buffer):
    pcm = np.clip(buffer, -1.0, 1.0)
    pcm16 = (pcm * 32767).astype(np.int16)
    with wave.open(path, "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(2)
        wav.setframerate(SAMPLE_RATE)
        wav.writeframes(pcm16.tobytes())


def main():
    project_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    audio_dir = os.path.join(project_root, "assets", "audio")
    os.makedirs(audio_dir, exist_ok=True)
    buffer = render()
    wav_path = os.path.join(audio_dir, "intro_theme.wav")
    write_wav(wav_path, buffer)
    peak = float(np.max(np.abs(buffer)))
    rms = float(np.sqrt(np.mean(buffer ** 2)))
    seam = float(np.max(np.abs(buffer[0] - buffer[-1])))
    print(f"intro theme: {DURATION:.0f}s stereo {SAMPLE_RATE} Hz, "
          f"peak {peak:.3f}, RMS {rms:.3f}, loop seam delta {seam:.4f}")
    print(f"wrote {wav_path}")
    ogg_path = os.path.join(audio_dir, "intro_theme.ogg")
    try:
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", wav_path,
             "-c:a", "libvorbis", "-q:a", "5", ogg_path],
            check=True)
        print(f"wrote {ogg_path} ({os.path.getsize(ogg_path)} bytes)")
        # The game loads the OGG; drop the 11 MB WAV master from the
        # project so exports stay small (rerun to regenerate it).
        os.remove(wav_path)
    except (FileNotFoundError, subprocess.CalledProcessError) as error:
        print(f"ffmpeg OGG encode skipped ({error}); WAV slot will be used",
              file=sys.stderr)


if __name__ == "__main__":
    main()
