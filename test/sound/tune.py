"""Three minutes of random notes and noise, different at every moment."""
import array, math, random, sys, wave
random.seed(3); rate = 16000; out = array.array('h', bytes(2 * rate * 200)); at = 0
while at < len(out) - rate:
    n = int(rate * random.uniform(.08, .5)); tones = [random.uniform(200, 3500) for _ in range(3)]
    for i in range(n):
        v = sum(math.sin(2 * math.pi * f * i / rate) for f in tones) * 2500 * math.exp(-3 * i / n) + random.gauss(0, 400)
        out[at + i] = int(max(-32000, min(32000, v)))
    at += n
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate); w.writeframes(out.tobytes()); w.close()
