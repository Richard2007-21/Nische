# Eigene Nische-Töne, neu synthetisiert (keine fremden Samples), nach gemessenen Eckdaten (Tonhöhe, Länge, Abklingen).
# Erzeugen: python3 toene.py <Ordner>  →  <Ordner>/<name>.wav, dann afconvert -f caff -d LEI16@44100 -c 1 x.wav x.caf
import sys, numpy as np
from scipy.io import wavfile
from scipy.signal import butter, lfilter
SR = 44100
out = sys.argv[1]
rng = np.random.default_rng(7)

def t(d): return np.arange(int(SR*d))/SR
def hp(x, f): b,a = butter(2, f/(SR/2), "high"); return lfilter(b,a,x)
def bp(x, lo, hi): b,a = butter(2, [lo/(SR/2), hi/(SR/2)], "band"); return lfilter(b,a,x)
def norm(x, dbfs): return x/np.abs(x).max()*10**(dbfs/20)
def fade(x, ms=8):
    n = int(SR*ms/1000); x[-n:] *= np.linspace(1,0,n); return x
def ton(freqs, d, decays, amps, attack=0.003, delay=0.0):
    tt = t(d); y = np.zeros_like(tt)
    for f,k,a in zip(freqs, decays, amps):
        y += a*np.sin(2*np.pi*f*tt + rng.uniform(0,2*np.pi))*np.exp(-tt/k)
    env = np.clip(tt/attack, 0, 1)
    y *= env
    if delay: y = np.concatenate([np.zeros(int(SR*delay)), y])[:len(tt)]
    return y

def schreiben(name, y):
    y = fade(y.copy()); wavfile.write(f"{out}/{name}.wav", SR, (y*32767).astype(np.int16))

# Sperren: kurzes helles Klicken (um 5 kHz), dann ein tiefer, gedämpfter Schlag (90–260 Hz) bei ~75 ms, 0,28 s
d = 0.284; tt = t(d)
klick = bp(rng.standard_normal(len(tt)), 3500, 7500)*np.exp(-tt/0.006)
schlag = ton([92, 128, 210, 262, 440, 700, 920], d, [0.029,0.025,0.021,0.019,0.015,0.012,0.010], [1,0.8,0.55,0.45,0.25,0.15,0.1], attack=0.002, delay=0.062)
rausch = bp(rng.standard_normal(len(tt)), 300, 3000)*np.exp(-np.maximum(tt-0.062,0)/0.02)*(tt>0.062)*0.35
schreiben("lock", norm(0.45*klick + schlag + rausch, -10.7))

# Entsperren: heller Anschlag, dann kurzer, klarer Ton um 2,6–3,1 kHz (Spitze bei ~110 ms), 0,27 s
d = 0.27; tt = t(d)
tick = hp(rng.standard_normal(len(tt)), 9000)*np.exp(-tt/0.004)*0.2
klang = ton([3080, 2650, 3780], d, [0.03, 0.04, 0.02], [0.35, 0.25, 0.12], attack=0.002, delay=0.012)
nach = ton([2600, 2650], d, [0.026, 0.028], [1.2, 0.8], attack=0.012, delay=0.098)
schreiben("unlock", norm(tick + klang + nach, -11.9))

# Termin: Glockenton aus 1354, 1709, 2031 Hz (dazu leise 3369, 4246), -20 dB nach ~0,55 s, 1,75 s
d = 1.743
y = ton([1354, 1709, 2031, 3369, 4246, 1808], d, [0.27,0.25,0.21,0.08,0.06,0.16], [0.9,1,0.85,0.25,0.2,0.3], attack=0.004, delay=0.06)
schreiben("event", norm(y, -17.5))

# Gong zur vollen Stunde: zwei Töne 1498 und 1997 Hz (Quarte) mit Obertönen, langes Ausklingen, 4,2 s
d = 4.237
a = ton([1498, 2497, 3995, 1586], d, [0.6, 0.27, 0.18, 0.36], [1, 0.3, 0.15, 0.2], attack=0.003)
b = ton([1997, 2243, 3995, 2995], d, [0.66, 0.3, 0.18, 0.24], [1, 0.3, 0.2, 0.2], attack=0.003, delay=0.03)
schreiben("chime", norm(0.8*a + b, -20.0))

# Losgehen: weiche Holz-/Marimba-Töne 663, 743, 889, 994 Hz nacheinander, 1,48 s
d = 1.476
y = (ton([663, 1326, 2652], d, [0.2,0.07,0.03], [1,0.25,0.08], attack=0.004) +
     ton([889, 1778], d, [0.21,0.07], [0.9,0.2], attack=0.004, delay=0.035) +
     ton([994, 1988, 743], d, [0.23,0.07,0.18], [1,0.2,0.4], attack=0.004, delay=0.06))
schreiben("directions", norm(y, -14.0))
print("ok")
