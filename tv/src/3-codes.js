// SHA-256 and the square code, written out because a page opened from the television's own disk has no crypto.subtle.
const sha256 = (text) => {
  const K = [], H = [], prime = (n) => { for (let i = 2; i * i <= n; i++) if (n % i === 0) return false; return true; };
  const frac = (x) => ((x - Math.floor(x)) * 4294967296) | 0;
  for (let n = 2; K.length < 64; n++) if (prime(n)) { if (H.length < 8) H.push(frac(Math.sqrt(n))); K.push(frac(Math.cbrt(n))); }
  const b = [...new TextEncoder().encode(text)], bits = b.length * 8;
  b.push(128);
  while (b.length % 64 !== 56) b.push(0);
  for (let i = 7; i >= 0; i--) b.push(Math.floor(bits / 2 ** (8 * i)) & 255);
  const r = (x, n) => (x >>> n) | (x << (32 - n));
  for (let o = 0; o < b.length; o += 64) {
    const w = [];
    for (let i = 0; i < 64; i++) {
      w[i] = i < 16 ? (b[o + i * 4] << 24) | (b[o + i * 4 + 1] << 16) | (b[o + i * 4 + 2] << 8) | b[o + i * 4 + 3]
        : (w[i - 16] + (r(w[i - 15], 7) ^ r(w[i - 15], 18) ^ (w[i - 15] >>> 3)) + w[i - 7] + (r(w[i - 2], 17) ^ r(w[i - 2], 19) ^ (w[i - 2] >>> 10))) | 0;
    }
    let [a, c, d, e, f, g, h, k] = H;
    for (let i = 0; i < 64; i++) {
      const t = (k + (r(f, 6) ^ r(f, 11) ^ r(f, 25)) + ((f & g) ^ (~f & h)) + K[i] + w[i]) | 0;
      const u = ((r(a, 2) ^ r(a, 13) ^ r(a, 22)) + ((a & c) ^ (a & d) ^ (c & d))) | 0;
      k = h; h = g; g = f; f = (e + t) | 0; e = d; d = c; c = a; a = (t + u) | 0;
    }
    [a, c, d, e, f, g, h, k].forEach((v, i) => { H[i] = (H[i] + v) | 0; });
  }
  return H.map((v) => (v >>> 0).toString(16).padStart(8, '0')).join('');
};

/** Squares of a code of at most 62 letters: version 4, middle correction, mask chosen by the usual penalties. */
const qrSquares = (text) => {
  const N = 33, data = [...new TextEncoder().encode(text)];
  const bits = [], push = (v, n) => { for (let i = n - 1; i >= 0; i--) bits.push((v >> i) & 1); };
  push(4, 4); push(data.length, 8);
  for (const d of data) push(d, 8);
  push(0, Math.min(4, 512 - bits.length));
  while (bits.length % 8) bits.push(0);
  const words = [];
  for (let i = 0; i < bits.length; i += 8) words.push(parseInt(bits.slice(i, i + 8).join(''), 2));
  for (let p = 0xec; words.length < 64; p ^= 0xec ^ 0x11) words.push(p);
  const mul = (x, y) => { let z = 0; for (let i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >> 7) * 0x11d); z ^= ((y >> i) & 1) * x; } return z; };
  const gen = Array(18).fill(0); gen[17] = 1;
  for (let i = 0, root = 1; i < 18; i++, root = mul(root, 2)) for (let j = 0; j < 18; j++) { gen[j] = mul(gen[j], root); if (j + 1 < 18) gen[j] ^= gen[j + 1]; }
  const check = (block) => { const r = Array(18).fill(0); for (const b of block) { const f = b ^ r.shift(); r.push(0); gen.forEach((g, i) => { r[i] ^= mul(g, f); }); } return r; };
  const A = words.slice(0, 32), B = words.slice(32), cA = check(A), cB = check(B), all = [];
  for (let i = 0; i < 32; i++) all.push(A[i], B[i]);
  for (let i = 0; i < 18; i++) all.push(cA[i], cB[i]);
  const grid = Array.from({ length: N }, () => Array(N).fill(0)), fixed = Array.from({ length: N }, () => Array(N).fill(false));
  const put = (x, y, v) => { if (x >= 0 && y >= 0 && x < N && y < N) { grid[y][x] = v ? 1 : 0; fixed[y][x] = true; } };
  for (let i = 0; i < N; i++) { put(6, i, i % 2 === 0); put(i, 6, i % 2 === 0); }
  for (const [cx, cy] of [[3, 3], [N - 4, 3], [3, N - 4]]) for (let y = -4; y <= 4; y++) for (let x = -4; x <= 4; x++) { const d = Math.max(Math.abs(x), Math.abs(y)); put(cx + x, cy + y, d !== 2 && d !== 4); }
  for (let y = -2; y <= 2; y++) for (let x = -2; x <= 2; x++) put(26 + x, 26 + y, Math.max(Math.abs(x), Math.abs(y)) !== 1);
  const format = (mask) => {
    let rem = mask;
    for (let i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    const f = ((mask << 10) | rem) ^ 0x5412, bit = (i) => (f >> i) & 1;
    for (let i = 0; i <= 5; i++) put(8, i, bit(i));
    put(8, 7, bit(6)); put(8, 8, bit(7)); put(7, 8, bit(8));
    for (let i = 9; i < 15; i++) put(14 - i, 8, bit(i));
    for (let i = 0; i < 8; i++) put(N - 1 - i, 8, bit(i));
    for (let i = 8; i < 15; i++) put(8, N - 15 + i, bit(i));
    put(8, N - 8, 1);
  };
  format(0);
  let at = 0;
  for (let right = N - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let v = 0; v < N; v++) for (let j = 0; j < 2; j++) {
      const x = right - j, y = ((right + 1) & 2) === 0 ? N - 1 - v : v;
      if (!fixed[y][x] && at < all.length * 8) { grid[y][x] = (all[at >> 3] >> (7 - (at & 7))) & 1; at++; }
    }
  }
  const masks = [(x, y) => (x + y) % 2, (x, y) => y % 2, (x) => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2,
    (x, y) => ((x * y) % 2) + ((x * y) % 3), (x, y) => (((x * y) % 2) + ((x * y) % 3)) % 2, (x, y) => (((x + y) % 2) + ((x * y) % 3)) % 2];
  const flip = (m) => { for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) if (!fixed[y][x] && masks[m](x, y) === 0) grid[y][x] ^= 1; };
  const penalty = () => {
    let p = 0, dark = 0;
    for (const g of [grid, grid[0].map((_, x) => grid.map((r) => r[x]))]) for (const row of g) {
      const s = row.join('');
      for (const run of s.match(/0{5,}|1{5,}/g) || []) p += run.length - 2;
      p += 40 * ((s.match(/(?=10111010000)/g) || []).length + (s.match(/(?=00001011101)/g) || []).length);
    }
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      dark += grid[y][x];
      if (x && y && grid[y][x] === grid[y - 1][x] && grid[y][x] === grid[y][x - 1] && grid[y][x] === grid[y - 1][x - 1]) p += 3;
    }
    return p + 10 * Math.floor(Math.abs((dark * 20) / (N * N) - 10));
  };
  let best = 0, least = Infinity;
  for (let m = 0; m < 8; m++) { flip(m); format(m); const p = penalty(); if (p < least) { least = p; best = m; } flip(m); }
  flip(best); format(best);
  return grid;
};
