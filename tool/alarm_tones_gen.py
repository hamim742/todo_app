"""Synthesizes the app's built-in alarm tones (original sounds, no third-party audio).
Run from app/:  python3 tool/alarm_tones_gen.py"""
import math, random, struct, wave

RATE = 22050
OUT = 'android/app/src/main/res/raw'


def blank(seconds):
    return [0.0] * int(RATE * seconds)


def note(buf, start, freq, dur, vol=1.0, partials=((1, 1.0),), decay=4.0, attack=0.005, glide=0.0):
    """Adds one note; `decay` is how fast it fades, `glide` bends the pitch (Hz per second)."""
    i0, phase = int(start * RATE), [0.0] * len(partials)
    for i in range(int(dur * RATE)):
        if i0 + i >= len(buf):
            break
        t = i / RATE
        env = min(1.0, t / attack) * math.exp(-decay * t) * min(1.0, (dur - t) / 0.02)
        s = 0.0
        for k, (mult, amp) in enumerate(partials):
            phase[k] += 2 * math.pi * (freq + glide * t) * mult / RATE
            s += amp * math.sin(phase[k])
        buf[i0 + i] += vol * env * s


BELL = ((1, 1.0), (2.0, 0.45), (2.76, 0.3), (5.4, 0.12))
WOOD = ((1, 1.0), (3.9, 0.22), (9.2, 0.05))
SOFT = ((1, 1.0), (2, 0.18))
SQUARE = ((1, 1.0), (3, 0.33), (5, 0.18), (7, 0.1))
C5, D5, E5, G5, A5, C6, D6, E6, G6 = 523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66, 1318.5, 1567.98


def morning_bell():
    b = blank(4.0)
    for i, f in enumerate((C5, E5, G5, C6)):
        note(b, i * 0.38, f, 2.2, partials=BELL, decay=2.2)
    return b


def soft_chime():
    b = blank(4.5)
    for i, f in enumerate((E5, G5, A5, G5, E5, D5, C5)):
        note(b, i * 0.48, f, 1.4, partials=SOFT, decay=2.6, attack=0.06)
    return b


def classic_beep():
    b = blank(2.0)
    for g in (0.0, 1.0):
        for i in range(4):
            note(b, g + i * 0.14, 2048, 0.08, partials=SQUARE, decay=0.5)
    return b


def digital():
    b = blank(2.4)
    for g in (0.0, 1.2):
        for i, f in enumerate((A5, E6, A5, E6, D6, G6)):
            note(b, g + i * 0.12, f, 0.11, partials=SQUARE, decay=1.5)
    return b


def marimba():
    b = blank(3.6)
    for i, f in enumerate((G5, C6, E6, C6, G5, E5, G5, C6, None, E6, G6)):
        if f:
            note(b, i * 0.26, f, 0.7, partials=WOOD, decay=6.0)
    return b


def birds():
    random.seed(7)
    b = blank(5.0)
    t = 0.1
    while t < 4.5:
        base = random.choice((2400, 2800, 3200, 3600))
        for i in range(random.randint(2, 5)):
            note(b, t + i * 0.11, base + random.randint(-150, 150), 0.08, decay=8, attack=0.015,
                 glide=random.choice((9000, -7000, 12000)))
        t += random.uniform(0.55, 0.85)
    return b


def waves():
    b = blank(6.0)
    for i, chord in enumerate(((C5, E5, G5), (D5, G5, 987.77), (E5, A5, C6), (D5, G5, 987.77))):
        for f in chord:
            note(b, i * 1.45, f / 2, 1.9, vol=0.5, partials=SOFT, decay=1.0, attack=0.6)
    return b


def urgent():
    b = blank(2.4)
    for i in range(6):
        note(b, i * 0.4, 880 if i % 2 == 0 else 660, 0.36, partials=SQUARE, decay=0.3, glide=250)
    return b


TONES = {f.__name__: f for f in (morning_bell, soft_chime, classic_beep, digital, marimba, birds, waves, urgent)}

for name, make in TONES.items():
    buf = make()
    peak = max(abs(x) for x in buf) or 1.0
    with wave.open(f'{OUT}/tone_{name}.wav', 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(x / peak * 0.9 * 32767)) for x in buf))
    print(name, f'{len(buf) / RATE:.1f}s')
