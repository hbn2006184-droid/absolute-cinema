"""How far the guest stood from the host at every moment. The guest's copy has 25 s before it and runs 25/24 faster."""
import sys
def read(f):
    out = []
    for l in open(f):
        a = l.split()
        out.append((float(a[0]), None if a[1] == 'none' else float(a[1]), len(a) > 2 and a[2] == 'true'))
    return out
h, g = read('host.log'), read('guest.log')
first = next((t for t, p, _ in g if p), None)
if not first: print('::error::The guest never saw the film'); sys.exit(1)
print(f'::notice::The guest saw the film {first - g[0][0]:.1f} s after he knocked')
rows = []
for t, p, on in g:
    if p is None: continue
    b = next((i for i, x in enumerate(h) if x[0] > t), None)
    if not b or h[b][1] is None or h[b - 1][1] is None: continue
    (t0, p0, _), (t1, p1, _) = h[b - 1], h[b]
    if abs(p1 - p0) > 1: continue
    his = p0 + (p1 - p0) * (t - t0) / (t1 - t0)
    rows.append((t - first, (p - 25) * 25 / 24 - his, h[b][2]))
print('::notice::' + '%0A'.join(' '.join(f'{t:.0f}s:{e:+.2f}{"" if on else "p"}' for t, e, on in rows[i:i + 24:2]) for i in range(0, len(rows), 24)))
calm = sorted(abs(e) for t, e, on in rows if t > 25)
bad = not calm
if calm:
    half, most = calm[len(calm) // 2], calm[len(calm) * 9 // 10]
    print(f'::notice::Half of the time under {half * 1000:.0f} ms apart, nine tenths under {most * 1000:.0f} ms')
    bad = half > .2
# How long until they stood together again each time the host went far.
for (t0, p0, _), (t1, p1, _) in zip(h, h[1:]):
    if p0 is None or p1 is None or abs(p1 - p0) < 20: continue
    back = next((t - (t1 - first) for t, e, on in rows if t > t1 - first + .3 and abs(e) < .3), None)
    print(f'::notice::The host went from {p0:.0f} to {p1:.0f}: together again after {"never" if back is None else f"{back:.1f} s"}')
    if back is None or back > 15: print('::error::The guest hung'); bad = True
# The host's film must run as if nobody came: his clock and his film go on together, but for what he did himself.
late, slow = 0.0, []
for (t0, p0, on0), (t1, p1, on1) in zip(h, h[1:]):
    if p0 is None or p1 is None or not (on0 and on1) or t1 - h[0][0] < 12: continue
    lost = (t1 - t0) - (p1 - p0)
    if abs(lost) > 5: continue  # he moved the film
    late += lost
    if lost > .25: slow.append((t1 - first, lost))
print(f"::notice::The host's film lost {late:.2f} s in all. Moments it stood, from when the guest came in: {' '.join(f'{t:+.0f}s:{l:.2f}' for t, l in slow) or 'none'}")
if any(l > .6 for t, l in slow): print("::error::The host's film stood still"); bad = True
m = open('most.txt').read() if __import__('os').path.exists('most.txt') else ''
print('::notice::Lines at once to the source:', m)
if '3' in m: print('::error::Too many lines were opened'); bad = True
if bad: print('::error::The two are too far apart'); sys.exit(1)
