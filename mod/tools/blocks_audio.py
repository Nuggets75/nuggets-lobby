"""Block Drop's music and sounds -> games/blocks/sounds/NuggetsBlocks.xsb/.xwb

The music is our own chiptune arrangement of Korobeiniki, the 19th-century Russian folk song
(public domain): the folk melody with our own bass, harmony, arpeggios, drums and form.
Everything is synthesised here (band-limited pulse and triangle waves, noise drums), 32 kHz
mono, MS-ADPCM like the game's own banks.

    python3 blocks_audio.py [outdir] [--preview dir]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import xact  # noqa: E402

SR = 32000
# harmonics stop here: softer edges keep the 4-bit ADPCM noise down (about 35 dB under the music)
TOP = 6000
BANK = 'NuggetsBlocks'
OUT = os.path.join(os.path.dirname(os.path.realpath(__file__)), '..', '..', 'nuggets-lobby', 'games', 'blocks', 'sounds')

NOTE_INDEX = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}


def midi(name):
    n = NOTE_INDEX[name[0]]
    rest = name[1:]
    if rest.startswith('#'):
        n += 1
        rest = rest[1:]
    elif rest.startswith('b'):
        n -= 1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + n


def freq(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


# --------------------------------------------------------------------------
# instruments
# --------------------------------------------------------------------------

def pulse(f, n, duty):
    t = np.arange(n) / SR
    out = np.zeros(n)
    k = 1
    while k * f < TOP:
        out += (2 / (k * np.pi)) * np.sin(np.pi * k * duty) * np.cos(2 * np.pi * k * f * t)
        k += 1
    return out


def triangle(f, n):
    t = np.arange(n) / SR
    out = np.zeros(n)
    k = 1
    while k * f < TOP:
        out += (8 / np.pi ** 2) * ((-1) ** ((k - 1) // 2)) * np.sin(2 * np.pi * k * f * t) / (k * k)
        k += 2
    return out


def envelope(n, attack=0.004, decay=0.08, sustain=0.7, release=0.03, gate=None):
    """gate: samples the note is held; the release follows."""
    if gate is None:
        gate = n
    env = np.zeros(n)
    a = max(1, int(attack * SR))
    d = max(1, int(decay * SR))
    r = max(1, int(release * SR))
    i = np.arange(n)
    env = np.where(i < a, i / a, sustain + (1 - sustain) * np.exp(-(i - a) / d))
    rel = np.clip(1 - (i - gate) / r, 0, 1)
    env = np.where(i >= gate, env * rel, env)
    return env


def noise(n, seed):
    rng = np.random.default_rng(seed)
    return rng.uniform(-1, 1, n)


def highpass(x, amount=0.9):
    y = np.zeros_like(x)
    prev_x = prev_y = 0.0
    for i in range(len(x)):
        prev_y = amount * (prev_y + x[i] - prev_x)
        prev_x = x[i]
        y[i] = prev_y
    return y


def lowpass(x, a=0.2):
    y = np.zeros_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += a * (x[i] - acc)
        y[i] = acc
    return y


def kick():
    n = int(0.16 * SR)
    t = np.arange(n) / SR
    f = 45 + 95 * np.exp(-t / 0.03)
    phase = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(phase) * np.exp(-t / 0.09)


_SNARE = None
_HAT = None


def snare():
    global _SNARE
    if _SNARE is None:
        n = int(0.15 * SR)
        t = np.arange(n) / SR
        body = np.sin(2 * np.pi * 185 * t) * np.exp(-t / 0.03)
        hiss = highpass(noise(n, 3), 0.7) * np.exp(-t / 0.05)
        _SNARE = 0.5 * body + 0.8 * hiss
    return _SNARE


def hat():
    global _HAT
    if _HAT is None:
        n = int(0.05 * SR)
        t = np.arange(n) / SR
        _HAT = highpass(noise(n, 5), 0.5) * np.exp(-t / 0.012)
    return _HAT


def add(buf, at, sig, gain):
    i = int(round(at * SR))
    if i >= len(buf):
        return
    end = min(len(buf), i + len(sig))
    buf[i:end] += gain * sig[:end - i]


def echo(x, delay, feedback, mix):
    d = int(delay * SR)
    y = x.copy()
    for start in range(d, len(y), d):
        end = min(len(y), start + d)
        y[start:end] += feedback * y[start - d:end - d]
    return x * (1 - mix) + y * mix


# --------------------------------------------------------------------------
# the tune: Korobeiniki (folk, public domain), A minor
# --------------------------------------------------------------------------

# (note, beats); None is a rest
MELODY = [
    ('E5', 1), ('B4', .5), ('C5', .5), ('D5', 1), ('C5', .5), ('B4', .5),
    ('A4', 1), ('A4', .5), ('C5', .5), ('E5', 1), ('D5', .5), ('C5', .5),
    ('B4', 1.5), ('C5', .5), ('D5', 1), ('E5', 1),
    ('C5', 1), ('A4', 1), ('A4', 1), (None, 1),
    (None, .5), ('D5', 1), ('F5', .5), ('A5', 1), ('G5', .5), ('F5', .5),
    ('E5', 1.5), ('C5', .5), ('E5', 1), ('D5', .5), ('C5', .5),
    ('B4', 1), ('B4', .5), ('C5', .5), ('D5', 1), ('E5', 1),
    ('C5', 1), ('A4', 1), ('A4', 1), (None, 1),
]
# our harmonisation, one chord a bar
CHORDS = ['Am', 'Am', 'E', 'Am', 'Dm', 'C', 'E', 'Am']
CHORD_NOTES = {'Am': ['A', 'C', 'E'], 'E': ['E', 'G#', 'B'], 'Dm': ['D', 'F', 'A'], 'C': ['C', 'E', 'G']}
SCALE = ['A', 'B', 'C', 'D', 'E', 'F', 'G']


def third_below(name, chord):
    """The scale note two steps below (A minor; G sharp over the E chord), as a MIDI number."""
    scale = {9, 11, 0, 2, 4, 5, 7}
    if chord == 'E':
        scale = {9, 11, 0, 2, 4, 5, 8}
    m = midi(name)
    count = 0
    while True:
        m -= 1
        if m % 12 in scale:
            count += 1
            if count == 2:
                return m


def melody_events():
    t = 0.0
    out = []
    for note, beats in MELODY:
        if note:
            out.append((t, note, beats))
        t += beats
    assert abs(t - 32) < 1e-9, t
    return out


def render_music(bpm, sections, tail=1.2):
    beat = 60.0 / bpm
    bars = 8 * len(sections)
    length = bars * 4 * beat
    n = int((length + tail) * SR)
    lead = np.zeros(n)
    rest = np.zeros(n)
    mel = melody_events()
    for s, kind in enumerate(sections):
        base = s * 32 * beat
        # melody
        for (b, note, beats) in mel:
            at = base + b * beat
            dur = beats * beat
            bar = int(b // 4)
            m = midi(note)
            if kind == 'B':
                m -= 12
                ln = int((dur + 0.05) * SR)
                sig = triangle(freq(m), ln) * envelope(ln, 0.003, 0.12, 0.35, 0.03, int(dur * 0.55 * SR))
                add(lead, at, sig, 0.55)
            else:
                duty = 0.25 if kind == 'A' else 0.125
                ln = int((dur + 0.05) * SR)
                sig = pulse(freq(m), ln, duty) * envelope(ln, 0.004, 0.10, 0.6, 0.03, int(dur * 0.85 * SR))
                add(lead, at, sig, 0.30)
                if kind == 'A2':
                    h = third_below(note, CHORDS[bar])
                    sig = pulse(freq(h), ln, 0.25) * envelope(ln, 0.004, 0.10, 0.5, 0.03, int(dur * 0.8 * SR))
                    add(lead, at, sig, 0.13)
        for bar in range(8):
            chord = CHORDS[bar]
            notes = CHORD_NOTES[chord]
            bar_at = base + bar * 4 * beat
            root2 = midi(notes[0] + '2')
            fifth = root2 + 7
            if kind in ('A', 'A2'):
                # bass: root, fifth, octave, fifth in eighths
                pattern = [root2, fifth, root2 + 12, fifth] * 2
                for i, m in enumerate(pattern):
                    at = bar_at + i * beat / 2
                    ln = int(beat / 2 * SR)
                    sig = triangle(freq(m), ln) * envelope(ln, 0.003, 0.15, 0.8, 0.02, int(ln * 0.9))
                    add(rest, at, sig, 0.34)
                # drums
                for q in range(4):
                    at = bar_at + q * beat
                    if q % 2 == 0:
                        add(rest, at, kick(), 0.42)
                    else:
                        add(rest, at, snare(), 0.20)
                for e in range(8):
                    add(rest, bar_at + e * beat / 2, hat(), 0.09 if e % 2 else 0.05)
                if kind == 'A2':
                    # arpeggio in sixteenths: root, third, fifth, octave
                    tones = [midi(notes[0] + '4'), midi(notes[1] + '4'), midi(notes[2] + '4')]
                    tones = [m if m >= tones[0] else m + 12 for m in tones]
                    tones.append(tones[0] + 12)
                    for i in range(16):
                        m = tones[i % 4]
                        at = bar_at + i * beat / 4
                        ln = int(beat / 4 * SR)
                        sig = pulse(freq(m), ln, 0.5) * envelope(ln, 0.002, 0.03, 0.3, 0.01, int(ln * 0.7))
                        add(rest, at, sig, 0.06)
            else:
                # the quiet part: long bass, a soft pad, a kick a bar and the hats
                ln = int(4 * beat * SR)
                sig = triangle(freq(root2), ln) * envelope(ln, 0.01, 0.8, 0.6, 0.1, int(ln * 0.95))
                add(rest, bar_at, sig, 0.30)
                for name in notes:
                    m = midi(name + '4')
                    sig = pulse(freq(m), ln, 0.5) * envelope(ln, 0.25, 1.0, 0.8, 0.2, int(ln * 0.9))
                    add(rest, bar_at, sig, 0.025)
                add(rest, bar_at, kick(), 0.35)
                for e in range(8):
                    add(rest, bar_at + e * beat / 2, hat(), 0.06 if e % 2 else 0.035)
    lead = echo(lead, beat * 0.75, 0.3, 0.3)
    mix = lead + rest
    return mix, length


# --------------------------------------------------------------------------
# sounds
# --------------------------------------------------------------------------

def tone_seq(notes, step, duty=0.5, hold=None, decay=0.08, sustain=0.4, wave='pulse'):
    """notes: names; each starts `step` seconds after the last and lasts `hold`."""
    hold = hold or step
    total = step * (len(notes) - 1) + hold + 0.05
    out = np.zeros(int(total * SR))
    for i, name in enumerate(notes):
        ln = int((hold + 0.04) * SR)
        f = freq(midi(name))
        sig = pulse(f, ln, duty) if wave == 'pulse' else triangle(f, ln)
        sig = sig * envelope(ln, 0.002, decay, sustain, 0.03, int(hold * SR))
        add(out, i * step, sig, 1.0)
    return out


def sweep(f0, f1, dur, duty=0.5, curve=0.4):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t / (dur * curve))
    phase = np.cumsum(f) / SR
    sig = np.where((phase % 1.0) < duty, 1.0, -1.0)
    return lowpass(sig, 0.35) * envelope(n, 0.002, dur * 0.5, 0.3, 0.02, int(n * 0.8))


def sounds():
    s = {}
    s['bd_move'] = tone_seq(['E6'], 0.02, 0.5, hold=0.018, decay=0.01, sustain=0.2) * 0.35
    s['bd_rotate'] = tone_seq(['B5', 'E6'], 0.018, 0.25, hold=0.02, decay=0.015, sustain=0.3) * 0.4
    n = int(0.06 * SR)
    t = np.arange(n) / SR
    s['bd_lock'] = (lowpass(noise(n, 7), 0.25) * 0.8 + np.sin(2 * np.pi * 220 * t) * 0.5) * np.exp(-t / 0.015) * 0.5
    n = int(0.16 * SR)
    t = np.arange(n) / SR
    thump = np.sin(2 * np.pi * np.cumsum(50 + 160 * np.exp(-t / 0.025)) / SR) * np.exp(-t / 0.05)
    s['bd_drop'] = (thump + lowpass(noise(n, 9), 0.3) * np.exp(-t / 0.02) * 0.6) * 0.7
    s['bd_hold'] = sweep(500, 1100, 0.09, 0.5, 2.0) * 0.3
    s['bd_clear'] = tone_seq(['C6', 'E6', 'G6', 'C7'], 0.035, 0.25, hold=0.09, decay=0.06, sustain=0.3) * 0.45
    quad = tone_seq(['A5', 'C#6', 'E6', 'A6', 'C#7', 'E7'], 0.045, 0.25, hold=0.16, decay=0.1, sustain=0.35)
    shimmer = tone_seq(['A6', 'E7', 'A6', 'E7', 'A6', 'E7'], 0.05, 0.125, hold=0.05, decay=0.03, sustain=0.2)
    lag = int(0.2 * SR)
    both = np.zeros(max(len(quad), lag + len(shimmer)))
    both[:len(quad)] += quad
    both[lag:lag + len(shimmer)] += shimmer * 0.5
    s['bd_quad'] = both * 0.45
    s['bd_tspin'] = tone_seq(['D6', 'F6', 'A6', 'D7', 'A6', 'D7'], 0.03, 0.125, hold=0.06, decay=0.05, sustain=0.3) * 0.45
    s['bd_level'] = tone_seq(['A4', 'C5', 'E5', 'A5', 'C6', 'E6'], 0.06, 0.5, hold=0.12, decay=0.1, sustain=0.4) * 0.4
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    s['bd_garbage'] = (lowpass(noise(n, 11), 0.08) * 1.6 + np.sin(2 * np.pi * 70 * t)) * np.exp(-t / 0.07) * 0.55
    s['bd_over'] = tone_seq(['E5', 'D5', 'C5', 'B4', 'A4', 'E4', 'A3'], 0.14, 0.5, hold=0.16, decay=0.15,
                            sustain=0.5, wave='triangle') * 0.6
    s['bd_win'] = tone_seq(['A4', 'C#5', 'E5', 'A5', 'E5', 'A5', 'C#6', 'E6'], 0.09, 0.25, hold=0.11, decay=0.12,
                           sustain=0.5) * 0.45
    s['bd_beep'] = tone_seq(['A5'], 0.12, 0.5, hold=0.12, decay=0.1, sustain=0.6) * 0.35
    s['bd_go'] = tone_seq(['A6'], 0.25, 0.5, hold=0.25, decay=0.2, sustain=0.6) * 0.35
    s['bd_ko'] = sweep(1400, 120, 0.3, 0.25, 0.5) * 0.4
    return s


CUES = ['bd_music', 'bd_music_fast', 'bd_move', 'bd_rotate', 'bd_lock', 'bd_drop', 'bd_hold', 'bd_clear',
        'bd_quad', 'bd_tspin', 'bd_level', 'bd_garbage', 'bd_over', 'bd_win', 'bd_beep', 'bd_go', 'bd_ko']


def to16(x, peak):
    m = np.abs(x).max()
    if m > 0:
        x = x / m * peak
    return np.clip(np.round(x * 32767), -32768, 32767).astype(np.int16)


def main():
    out = OUT
    preview = None
    args = sys.argv[1:]
    if '--preview' in args:
        i = args.index('--preview')
        preview = args[i + 1]
        del args[i:i + 2]
    if args:
        out = args[0]
    os.makedirs(out, exist_ok=True)
    music, music_len = render_music(150, ['A', 'A2', 'B'])
    fast, fast_len = render_music(190, ['A', 'A2'])
    sfx = sounds()
    pcm = {'bd_music': to16(music, 0.55), 'bd_music_fast': to16(fast, 0.55)}
    for name, sig in sfx.items():
        pcm[name] = to16(sig, 0.62)
    waves = []
    for name in CUES:
        data, nsamp = xact.encode_adpcm(pcm[name])
        waves.append((data, nsamp))
    xact.write_xwb(os.path.join(out, BANK + '.xwb'), BANK, waves, SR)
    xact.write_xsb(os.path.join(out, BANK + '.xsb'), BANK, CUES)
    print('music loop %.3f s (150 bpm), fast loop %.3f s (190 bpm)' % (music_len, fast_len))
    for name in CUES:
        print('  %-14s %6.2f s' % (name, len(pcm[name]) / SR))
    if preview:
        import wave
        os.makedirs(preview, exist_ok=True)
        for name in CUES:
            dec = np.array(xact.decode_adpcm(waves[CUES.index(name)][0])[:waves[CUES.index(name)][1]], dtype=np.int16)
            with wave.open(os.path.join(preview, name + '.wav'), 'wb') as w:
                w.setnchannels(1)
                w.setsampwidth(2)
                w.setframerate(SR)
                w.writeframes(dec.tobytes())


if __name__ == '__main__':
    main()
