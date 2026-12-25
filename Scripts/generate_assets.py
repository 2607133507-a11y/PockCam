import math
import os
import random
import struct
import wave
import urllib.request
from PIL import Image

BASE = r"E:\工作\开发项目\PockCam\PockCam\Resources"
ICON_DIR = os.path.join(BASE, "Assets.xcassets", "AppIcon.appiconset")
SOUND_DIR = os.path.join(BASE, "Sounds")
os.makedirs(ICON_DIR, exist_ok=True)
os.makedirs(SOUND_DIR, exist_ok=True)

# 1. Download generated icon and normalize to 1024x1024 RGB
icon_url = "https://aka.doubaocdn.com/s/CuawErWnZq"
tmp_icon = os.path.join(ICON_DIR, "_raw_icon.png")
try:
    urllib.request.urlretrieve(icon_url, tmp_icon)
    im = Image.open(tmp_icon).convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS)
    im.save(os.path.join(ICON_DIR, "AppIcon.png"), format="PNG", optimize=True)
    os.remove(tmp_icon)
    print("AppIcon.png saved:", Image.open(os.path.join(ICON_DIR, "AppIcon.png")).size)
except Exception as e:
    print("Icon download error, drawing vector fallback:", e)
    im = Image.new("RGB", (1024, 1024), (16, 22, 34))
    from PIL import ImageDraw
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((160, 260, 864, 790), radius=90, fill=(103, 213, 195))
    d.rounded_rectangle((180, 230, 844, 340), radius=50, fill=(244, 238, 220))
    d.ellipse((332, 332, 692, 692), fill=(235, 90, 68))
    d.ellipse((385, 385, 639, 639), fill=(22, 36, 56))
    d.ellipse((420, 425, 455, 460), fill=(255, 235, 110))
    d.ellipse((730, 290, 800, 360), fill=(241, 198, 67))
    im.save(os.path.join(ICON_DIR, "AppIcon.png"))

# 2. Synthesize original toy camera sounds
SR = 44100
random.seed(42)

def write_wav(name, samples):
    path = os.path.join(SOUND_DIR, name + ".wav")
    peak = max(1e-6, max(abs(x) for x in samples))
    scale = min(1.0, 0.88 / peak) if peak > 0.88 else 1.0
    pcm = bytearray()
    for x in samples:
        v = int(max(-1.0, min(1.0, x * scale)) * 32767)
        pcm += struct.pack("<h", v)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(bytes(pcm))
    print("Wrote", path, len(samples))

def click_burst(t, freq, decay, noise_mix, phase_seed):
    n = random.Random(phase_seed + int(t * SR)).uniform(-1, 1)
    return (math.sin(2 * math.pi * freq * t) * (1 - noise_mix) + n * noise_mix) * math.exp(-decay * t)

# Tick: crisp knurled detent
dur = 0.024
s = []
lp = 0.0
for i in range(int(SR * dur)):
    t = i / SR
    env = math.exp(-t * 240.0)
    raw = random.uniform(-1, 1) * 0.55 + math.sin(2 * math.pi * 2900 * t) * 0.7
    lp = lp * 0.35 + raw * 0.65
    s.append(lp * env * 0.55)
write_wav("tick", s)

# Click: soft button thock
dur = 0.055
s = []
phase = 0.0
for i in range(int(SR * dur)):
    t = i / SR
    freq = 220 + 900 * math.exp(-t * 120)
    phase += 2 * math.pi * freq / SR
    body = math.sin(phase) * math.exp(-t * 55) * 0.8
    trans = random.uniform(-1, 1) * math.exp(-t * 700) * 0.45
    s.append(body + trans)
write_wav("click", s)

# Shutter: mirror slap + curtain snap, mechanical resonance
dur = 0.19
s = []
lp1 = 0.0
for i in range(int(SR * dur)):
    t = i / SR
    v = 0.0
    # first curtain
    if t < 0.09:
        n = random.uniform(-1, 1)
        lp1 = lp1 * 0.55 + n * 0.45
        v += (lp1 * 1.3 + math.sin(2 * math.pi * 480 * t) * 0.5) * math.exp(-t * 95)
        v += math.sin(2 * math.pi * 1350 * t) * math.exp(-t * 180) * 0.35
    # second curtain at 52ms
    if t >= 0.052:
        t2 = t - 0.052
        n2 = random.uniform(-1, 1)
        v += (n2 * 0.5 + math.sin(2 * math.pi * 720 * t2) * 0.65) * math.exp(-t2 * 120) * 0.85
        v += math.sin(2 * math.pi * 1800 * t2) * math.exp(-t2 * 230) * 0.25
    # spring tail
    v += math.sin(2 * math.pi * 240 * t) * math.exp(-t * 38) * 0.18
    s.append(v * 0.72)
write_wav("shutter", s)

# Slide: plastic latch travel + lock click
dur = 0.11
s = []
lp2 = 0.0
for i in range(int(SR * dur)):
    t = i / SR
    n = random.uniform(-1, 1)
    lp2 = lp2 * 0.85 + n * 0.15
    slide_env = math.sin(math.pi * min(1.0, t / 0.075)) * (1 if t < 0.075 else 0)
    v = lp2 * slide_env * 1.6
    if t >= 0.072:
        t2 = t - 0.072
        v += math.sin(2 * math.pi * 1100 * t2) * math.exp(-t2 * 150) * 0.65 + n * math.exp(-t2 * 500) * 0.4
    s.append(v * 0.7)
write_wav("slide", s)

# Lock: AE/AF lock warm two-tick
dur = 0.16
s = []
for i in range(int(SR * dur)):
    t = i / SR
    v = 0.0
    for start, f in ((0.0, 1400.0), (0.065, 1900.0)):
        if t >= start:
            tt = t - start
            v += math.sin(2 * math.pi * f * tt) * math.exp(-tt * 110) * 0.35
            v += random.uniform(-1, 1) * math.exp(-tt * 600) * 0.25
    s.append(v)
write_wav("lock", s)
