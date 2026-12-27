"""Render the original interface, formation and field sounds. Requires NumPy."""
from pathlib import Path
import wave

import numpy as np


RATE = 24000
OUT = Path(__file__).resolve().parents[2] / "audio" / "effects"
TAU = 2 * np.pi
rng = np.random.default_rng(610)


class Cue:
    def __init__(self):
        self.mix = np.zeros(4 * RATE)
        self.end = 0

    def add(self, at, audio):
        start = round(RATE * at)
        self.end = max(self.end, start + len(audio))
        self.mix[start:start + len(audio)] += audio

    def tone(self, at, hz, length, level, bend=0, attack=.002, decay=6):
        t = np.arange(round(length * RATE)) / RATE
        phase = hz * t + bend * (1 - np.exp(-38 * t)) / 38
        envelope = np.minimum(1, t / attack) * np.exp(-decay * t / length)
        self.add(at, level * np.sin(TAU * phase) * envelope)

    def noise(self, at, low, high, length, level, attack=.001, decay=6):
        t = np.arange(round(length * RATE)) / RATE
        f = np.fft.rfftfreq(len(t), 1 / RATE)
        spectrum = np.fft.rfft(rng.standard_normal(len(t)))
        spectrum *= np.exp(-((f - (low + high) / 2) / ((high - low) / 2)) ** 2)
        band = np.fft.irfft(spectrum, n=len(t))
        envelope = np.minimum(t / attack, 1) * np.exp(-decay * t / length)
        self.add(at, level * band / np.std(band) * envelope)

    def tap(self, at, hz, level=1):
        self.tone(at, hz, .084, level, 70, .0006)
        self.tone(at, hz * 1.51, .064, level * .41)
        self.noise(at, 760, 3700, .042, level * .32)

    def metal(self, at, hz, length, level=1, partials=None):
        self.noise(at, 1900, 6900, .048, .45 * level)
        for partial, strength in partials or [(1, .8), (1.49, .33), (2.63, .19), (3.91, .08)]:
            self.tone(at, hz * partial, length / partial ** .43, strength * level)

    def thump(self, at, hz, length, level=1):
        self.tone(at, hz, length, level, hz * 1.48)
        self.tone(at, hz * 1.57, length * .73, level * .48, hz * .82)
        self.noise(at, 100, 660, length * .8, level * .46)
        self.noise(at, 920, 3200, .035, level * .27)

    def horns(self, notes, root):
        for beat, midi, seconds in notes:
            freq = 440 * 2 ** ((midi - 69) / 12)
            t = np.arange(round(seconds * RATE)) / RATE
            env = np.minimum(1, t / .032) * np.minimum(1, (seconds - t) / .13)
            env *= .65 + .35 * np.exp(-4 * t)
            for ratio, level in [(1, 1), (1.004, .54), (.5, .32)]:
                phase = TAU * (freq * ratio * t + .024 * np.sin(TAU * 5 * t)
                               + .11 * np.exp(-42 * t))
                tone = np.sin(phase) + .52 * np.sin(2 * phase) + .28 * np.sin(3 * phase)
                tone += .12 * np.sin(4 * phase) + .06 * np.sin(5 * phase)
                self.add(beat, level * env * tone)
            self.noise(beat, 440, 1550, seconds, .14, .018)
        self.thump(0, root, .64, 2)
        self.thump(notes[-1][0], root, .88, 2)

    def save(self, key, db=-22, room=.1, tail=.2):
        # Irregular early taps plus a dense, band-limited decaying tail. Uniform
        # 17 ms full-buffer repeats produced a ~59 Hz flutter and comb filter.
        # Match the loudest 80 ms so short hits keep their dynamics.
        dry = self.mix[:self.end].copy()
        n = max(round(tail * RATE), 240)
        t = np.arange(n) / RATE
        ir = np.zeros(n)
        for delay, gain in ((.0073, .5), (.0131, .36), (.0217, .26), (.0349, .18), (.0533, .12)):
            idx = round(delay * RATE)
            if idx < n:
                ir[idx] += gain
        f = np.fft.rfftfreq(n, 1 / RATE)
        shape = np.exp(-((f - 1700) / 1500) ** 2)
        diffuse = np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) * shape, n=n)
        diffuse /= np.sqrt(np.mean(diffuse ** 2))
        ir += diffuse * np.exp(-5 * t / tail) * .0016
        size = len(dry) + n
        wet = np.fft.irfft(np.fft.rfft(dry, size) * np.fft.rfft(ir, size), size)
        samples = np.zeros(size)
        samples[:len(dry)] = dry
        samples += wet * room
        samples -= samples.mean()
        samples[:16] *= np.linspace(0, 1, 16)
        samples[-480:] *= np.linspace(1, 0, 480)
        integral = np.concatenate(([0.0], np.cumsum(samples ** 2)))
        window = min(int(.08 * RATE), len(samples))
        rms = np.sqrt(np.max(integral[window:] - integral[:-window]) / window)
        samples *= min(.62 / np.max(np.abs(samples)), 10 ** (db / 20) / rms)
        with wave.open(str(OUT / (key + ".wav")), "wb") as out:
            out.setparams((1, 2, RATE, 0, "NONE", ""))
            out.writeframes(np.rint(samples * 32767).astype("<i2").tobytes())


def interface():
    for name, pitches in {
        "click": [660], "select": [490, 734], "back": [488, 326],
        "open": [330, 494, 659], "confirm": [587, 880], "pause": [440, 370],
        "resume": [370, 554], "speed": [315, 485, 804], "save": [740, 988],
    }.items():
        s = Cue()
        for i, hz in enumerate(pitches):
            # One muted mechanical click, no rising melody over the battle music.
            if name == "speed":
                s.tap(0, hz, (.88, .44, .17)[i])
            else:
                s.tap(i * .043, hz)
        if name in ("confirm", "save"):
            s.metal(.067, pitches[-1] * 1.5, .4, .48)
        s.save(name, -26 if name in ("click", "speed") else -24, .045)
    s = Cue()
    for t in [0, .025, .052, .082]:
        s.noise(t, 550, 3200, .112, 1, .024, 3)
    s.tap(.108, 390)
    s.save("page", -28)
    s = Cue()
    for t in (0, .09):
        s.tone(t, 167, .18, 1, 85)
        s.tone(t, 250, .16, .61, 100)
    s.save("error", -23)
    s = Cue()
    for t, hz in [(0, 1380), (.054, 2010), (.12, 1640), (.18, 2070)]:
        s.metal(t, hz, .32, .8)
    s.save("coin", -26)


def formations():
    for key, notes in {"recruit": [294, 440], "place": [230],
                       "order": [390, 585], "target": [587, 294]}.items():
        s = Cue()
        s.thump(0, 116, .27)
        s.noise(0, 200, 2500, .23, .24)
        for i, hz in enumerate(notes):
            s.tone(i * .069, hz, .29, .68, 12)
            s.tone(i * .069, hz * 2, .18, .19)
        if key == "target":
            s.metal(.051, 940, .32, .7)
        if key == "recruit":
            s.metal(.11, 1160, .37, .56)
        s.save(key)
    s = Cue()
    for i, hz in enumerate([392, 588]):
        s.metal(.085 * i, hz, .32, .8)
        s.tone(.085 * i, hz / 2, .26, .6)
    s.tone(0, 98, .2, .7, 50, .002, 6)
    s.save("rally", -22, .1, .18)
    for key, pitches in {"upgrade": [392, 494, 587, 784], "capture": [294, 440, 587],
                         "alert": [293, 277]}.items():
        s = Cue()
        for i, hz in enumerate(pitches):
            s.metal(.085 * i, hz, .54)
            s.tone(.085 * i, hz / 2, .48, .84)
        s.thump(0, 97, .44)
        s.save(key, -21, .14)
    s = Cue()
    for t in (0, .084, .215, .28):
        s.thump(t, 118, .22)
        s.tap(t + .01, 460, .56)
    s.save("move", -23)
    for name, root, notes in [
        ("start", 73, [(0, 50, .19), (.16, 57, .52)]),
        ("victory", 65, [(0, 55, .26), (.24, 60, .24), (.47, 64, .25), (.7, 67, .76),
                         (.7, 60, .83)]),
        ("defeat", 73, [(0, 57, .44), (.34, 53, .5), (.77, 50, .93), (.77, 45, 1.02)]),
        ("draw", 82, [(0, 52, .41), (.36, 55, .32), (.62, 52, .64)]),
    ]:
        s = Cue()
        s.horns(notes, root)
        s.save(name, -19, .19)


def field():
    # Single war-drum stroke: the old 67/89 Hz pair overlapped into a muddy beat.
    s = Cue()
    s.tone(0, 78, .34, 1, 95, .0015, 6)
    s.tone(0, 124, .2, .28, 40, .001, 5)
    s.noise(0, 700, 2800, .045, .5, .001, 7)
    s.save("drum", -23, .08, .2)
    # Spear brace: one steel ring plus a brace knock, without the 990/1430 Hz tritone beating.
    s = Cue()
    s.tone(0, 122, .14, .9, 110, .001, 7)
    s.noise(0, 500, 2600, .06, .5, .001, 6)
    s.metal(.008, 1318, .26, .72, [(1, .7), (2.71, .22), (4.12, .12)])
    s.save("ring", -23, .1, .2)
    # Rout collapse: short two-note brassy drop and dispersing movement, not a sine slide whistle.
    s = Cue()
    for at, hz in ((0, 220), (.14, 164.8)):
        for ratio, strength in ((1, .8), (2, .4), (3, .22), (4, .1)):
            s.tone(at, hz * ratio, .24, strength, 0, .014, 4)
    s.noise(0, 300, 1800, .4, .38, .04, 4)
    s.save("fall", -23, .1, .2)
    s = Cue()
    s.tone(0, 88, .2, .7, 60, .001, 6)
    for i in range(5):
        s.noise(.03 + i * .045, 300, 1800 - i * 180, .2, .26, .025, 5)
    s.save("vanish", -25, .08, .18)
    for name, steps in [("march", [0, .13, .28, .41]), ("gallop", [0, .072, .145, .31])]:
        s = Cue()
        for i, t in enumerate(steps):
            accent = .65 if i % 2 else 1
            if name == "march":
                s.tone(t, rng.uniform(85, 105), .11, accent, 45, .001, 7)
                s.noise(t, 250, 1300, .06, .26, .003, 6)
            else:
                hz = rng.uniform(340, 430)
                s.tone(t, hz, .055, accent * .8, hz * .8, .0008, 6)
                s.noise(t, 900, 3400, .025, accent * .5, .0008, 6)
                s.tone(t, 105, .08, accent * .45, 60, .001, 6)
        s.save(name, -29 if name == "march" else -28, .05, .14)
    # Bow volley: staggered string thrums and fletching whooshes, no upward sine chirps.
    s = Cue()
    for t in [0, .022, .045, .067, .091, .112]:
        t += rng.uniform(0, .006)
        s.tone(t, rng.uniform(165, 205), .055, .26, 40, .001, 7)
        s.noise(t, 900, 2800, .075, .42, .004, 5)
    s.noise(.03, 1100, 3800, .22, .2, .045, 4.5)
    s.save("volley", -26, .06, .16)
    # Body impact: short pitch-dropping thud plus crunch and armor transient.
    s = Cue()
    s.tone(0, 145, .13, 1, 150, .001, 7)
    s.noise(0, 350, 2100, .075, .85, .001, 7)
    s.noise(0, 1800, 5200, .025, .4, .0007, 6)
    s.tone(.012, 2150, .05, .12, 0, .001, 6)
    s.save("hit", -25, .07, .15)
    # Arrow release: string snap and a short flight whoosh instead of a 104 Hz tom ring.
    s = Cue()
    s.tone(0, 230, .07, .55, 190, .0008, 7)
    s.noise(0, 1400, 5600, .035, .9, .0007, 6)
    s.noise(.018, 800, 3200, .16, .45, .012, 5)
    s.save("shot", -24, .07, .15)
    # Siege stone hit: low thud with mid body, crunch and light debris ticks.
    s = Cue()
    s.tone(0, 64, .32, 1, 85, .001, 6)
    s.tone(0, 96, .18, .3, 30, .001, 6)
    s.noise(0, 220, 1500, .24, .8, .001, 5)
    for dt in (.05, .09, .14, .2):
        s.noise(dt, 900, 3600, .03, .16, .001, 6)
    s.save("siege", -23, .1, .2)
    # Blade clash: high steel partials that decay quickly, plus a light deflection.
    s = Cue()
    steel = [(1, .55), (1.37, .35), (2.17, .22), (3.03, .12)]
    s.metal(0, 2450, .12, .85, steel)
    s.noise(0, 2600, 8200, .035, .65, .0006, 6)
    s.tone(0, 170, .06, .32, 90, .001, 6)
    s.metal(.048, 2760, .09, .34, steel)
    s.save("clash", -25, .08, .18)


def wonders():
    s = Cue()
    for i, hz in enumerate([523, 784, 1047, 1175, 1568]):
        s.metal(.066 * i, hz, .79, .75)
    s.noise(0, 340, 3400, .92, 1.2, .21, 4)
    s.thump(.24, 92, .73, 1.3)
    s.save("phoenix", -22, .2)
    s = Cue()
    for t in [0, .13, .29]:
        s.noise(t, 100, 940, .28, 1, .045, 4)
        s.noise(t + .04, 1100, 4800, .22, .25, .02, 5)
    s.thump(.27, 83, .59, 1.3)
    s.tone(.28, 220, .48, .82, 92)
    s.tone(.28, 330, .48, .48, 138)
    s.save("banner", -22, .12)
    s = Cue()
    for at, hz in [(0, 295), (.31, 485), (.83, 370), (1.49, 230)]:
        s.noise(at, hz * .6, hz * 2, 2.0, .9, .48, 4.5)
        s.noise(at, hz * 2.3, hz * 2.4, 1.65, .42, .43, 5)
    s.save("wind", -30, .065)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    interface()
    formations()
    field()
    wonders()
