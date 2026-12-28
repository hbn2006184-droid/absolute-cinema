"""How far the guest stood from the host at every moment. The guest's copy has 12.4 s before it and runs 25/24 faster."""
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
    rows.append((t - first, (p - 12.4) * 25 / 24 - his, h[b][2]))
print('::notice::' + '%0A'.join(' '.join(f'{t:.0f}s:{e:+.2f}{"" if on else "p"}' for t, e, on in rows[i:i + 24:2]) for i in range(0, len(rows), 24)))
calm = sorted(abs(e) for t, e, on in rows if t > 8)
bad = not calm
if calm:
    half, most = calm[len(calm) // 2], calm[len(calm) * 9 // 10]
    print(f'::notice::Half of the time under {half * 1000:.0f} ms apart, nine tenths under {most * 1000:.0f} ms')
    bad = most > 1.5 or half > .2
if bad: print('::error::The two are too far apart'); sys.exit(1)
