/** The web of cracks that a blow leaves in the windscreen. Laminated glass: two panes with a tough film between them, it cracks but stays where it is. Lengths in mm on the unrolled pane (surface.ts).
 *
 * Grows like the real thing: long cracks run outwards from the place of the blow and fork, then the strips between them break across. A crack ends where it meets another one, it cannot cross a gap; only now and then it lies in the other one of the two panes and passes.
 * So a second blow fits into the web of the first. Everything comes from the star itself and the stars before it: a replay gets the same web again. */
import { BOX, inset, planeOfCar } from './surface';
import { Random } from './rain';

export interface Blow { x: number; y: number; z: number; /** .35 … 1 */ force: number; /** 0 … 1 */ seed: number }
/** Numbers per piece of a crack: from (2), to (2) · way of the crack from the middle of the star to `from` · width of the gap at both ends · tangent of half the bend at both ends · how deep the faces reach into the glass · seed of the crack · number of the star. */
export const PIECE = 12;
const TAU = Math.PI * 2, CELL = 16, COLUMNS = Math.ceil((BOX[2] - BOX[0]) / CELL) + 1, turn = (a: number) => a - TAU * Math.round(a / TAU);

interface Crack { x: number[]; y: number[]; run: number[]; gap: number; deep: number; seed: number }
/** How a crack finds its way: back to the direction `aim` over `home` mm, trembling, swaying in long bends (1/mm), with a kink every so many mm. */
interface Way { aim: (x: number, y: number) => number; home: number; shake: number; sway?: number; kink?: number }
/** Middle on the pane, radius of the crushed glass, radius of the dense part of the web, way of the longest crack. */
export interface Star { x: number; y: number; core: number; reach: number; way: number; force: number }
/** Side of the square around a star, mm = texels, for which tiles() tells how the pieces between the cracks lie. */
export const TILES = 320;

export class Web {
  readonly pieces: number[] = []; readonly stars: Star[] = []; private lines: number[] = []; private near = new Map<number, number[]>(); private R = new Random(1); private hard = 0;

  add(h: Blow) {
    const R = this.R = new Random(Math.floor((h.seed + Math.abs(h.x) * 7.7) % 1 * 2 ** 32)), r = () => R.next(), f = h.force, hard = Math.max(0, f - .6) / .4, [cx, cy] = planeOfCar(h.x, h.z), core = 9 + 9 * f + 16 * hard, reach = 110 + 220 * f + 90 * hard, web = core + 24 + 46 * f, star = this.stars.length; this.stars.push({ x: cx, y: cy, core, reach, way: 0, force: f }); this.hard = .35 + .55 * f;
    const outward = (x: number, y: number) => Math.atan2(y - cy, x - cx), long: Crack[] = [], all: Crack[] = [], keep = (c: Crack, to: Crack[]) => { this.put(c, star); all.push(c); to.push(c); };
    // from the middle to the outside. Neighbours take the tension from each other: next to a long crack a short one; a few run on for a long way, after a hard blow up to the edge
    const n = Math.round(13 + 8 * f + 3 * r()), lone = Math.round(1.6 + 2.6 * f + 3 * hard), far = new Set(Array.from({ length: lone }, (_, k) => Math.floor((k + .8 * r()) * n / lone))), a0 = TAU * r();
    for (let i = 0; i < n; i++) {
      const alone = far.has(i), a = a0 + (i + .8 * (r() - .5)) * TAU / n, s = core * (.35 + .4 * r()), length = alone ? (f > .6 && r() < .8 ? 2000 : reach * (1.4 + 1.8 * r())) : reach * (i % 2 ? .22 + .5 * r() : .4 + .8 * r());
      keep(this.grow(cx + s * Math.cos(a), cy + s * Math.sin(a), a, s, length, { aim: outward, home: alone ? 320 : 150, shake: .003, sway: alone ? .003 : .002, kink: alone ? 240 : 130 }, .14 + (.16 + .2 * f) * r(), .7 + .6 * r()), long);
    }
    // forks: both arms go on outwards
    for (let i = 0; i < long.length && long.length < n * 1.7; i++) { const c = long[i], end = c.run[c.run.length - 1]; if (r() > .2 + .25 * f + (end > reach * 1.3 ? .4 : 0)) continue; const at = c.run[0] + (end - c.run[0]) * (.12 + .5 * r()), p = this.at(c, at), d = this.grow(p[0], p[1], p[2] + (r() < .5 ? -1 : 1) * (.3 + .4 * r()), at, Math.min((end - at) * (.4 + .6 * r()), reach * .9) + 8, { aim: outward, home: 140, shake: .003, sway: .0024, kink: 130 }, c.gap * (.5 + .4 * r()), .8 + .4 * r()); if (d.x.length > 2) keep(d, long); }
    // a burst of short hairs out of the middle
    const hairs: Crack[] = []; for (let k = Math.round(26 + 34 * f), i = 0; i < k; i++) { const a = a0 + (i + r()) * TAU / k, s = core * (.25 + .6 * r()); keep(this.grow(cx + s * Math.cos(a), cy + s * Math.sin(a), a + .12 * R.gauss(), s, core * (.5 + 2.6 * r() ** 2.2), { aim: outward, home: 60, shake: .008 }, .08 + .1 * r(), .7 + .6 * r()), hairs); }
    // around the middle: rings of short straight pieces from one long crack to the next, close together inside; further out hardly a strip breaks across
    const dense = r() * TAU, rings: Crack[] = [];
    for (let q = core * 1.1, step = 0; q < web * 1.5; q += step) {
      step = (4 + .24 * q) * (.65 + .7 * r()); const cross = long.map(c => ({ c, at: this.cut(c, cx, cy, q) })).filter(k => k.at >= 0).map(k => { const p = this.at(k.c, k.at); return { c: k.c, o: outward(p[0], p[1]) }; }).sort((a, b) => a.o - b.o); let s = 0;
      cross.forEach((k, i) => {
        const next = cross[(i + 1) % cross.length], wide = next.o - k.o + (i === cross.length - 1 ? TAU : 0), from = s && r() < .45 ? s : q * (1 + (.04 + .11 * Math.min(1, q / 60)) * (2 * r() - 1)); s = 0;
        if (wide > 1.7 || r() > (1.02 - .62 * q / web) * Math.min(1, .25 + 1.1 * wide * q / step) * (1 + .35 * Math.cos(k.o - dense) * q / web)) return; const at = this.cut(k.c, cx, cy, from), to = q * (1 + (.04 + .11 * Math.min(1, q / 60)) * (2 * r() - 1)); if (at < 0) return;
        const p = this.at(k.c, at), d = Math.atan2(cy + to * Math.sin(next.o) - p[1], cx + to * Math.cos(next.o) - p[0]), g = this.grow(p[0], p[1], d, at, 1.3 * Math.hypot(cy + to * Math.sin(next.o) - p[1], cx + to * Math.cos(next.o) - p[0]) + 2, { aim: () => d, home: 60, shake: .008, kink: 60 }, .06 + .14 * r(), .7 + .6 * r()); if (!g.met && r() < .85) return; keep(g, rings); s = to;
      });
    }
    // hair cracks that branch off and end blind; next to the middle everything is broken small
    for (let k = Math.round(14 + 26 * f); k > 0; k--) { const c = all[Math.floor(r() * all.length)], at = c.run[0] + (c.run[c.run.length - 1] - c.run[0]) * r(), p = this.at(c, at), q = Math.hypot(p[0] - cx, p[1] - cy); if (q > web * 1.6) continue; keep(this.grow(p[0], p[1], p[2] + (r() < .5 ? -1 : 1) * (.4 + 1.1 * r()), at, 2.5 + (.05 + .12 * r()) * q, { aim: () => p[2], home: 1e9, shake: .012 }, .04 + .08 * r(), .5 + .5 * r()), rings); }
    for (let k = Math.round(40 + 80 * f); k > 0; k--) { const o = TAU * r(), q = core * 2 * r() ** 1.2, d = o + (r() < .6 ? Math.PI / 2 : 0) + .5 * R.gauss(); keep(this.grow(cx + q * Math.cos(o), cy + q * Math.sin(o), d, q, 1.5 + core * .55 * r(), { aim: () => d, home: 1e9, shake: .02 }, .08 + .14 * r(), .8 + .8 * r()), rings); }
  }

  /** Runs from x, y in the direction a for `length` mm, or until it meets another crack or the edge. */
  private grow(x: number, y: number, a: number, run: number, length: number, w: Way, gap: number, deep: number): Crack & { met: boolean } {
    const R = this.R, c = { x: [x], y: [y], run: [run], gap, deep, seed: R.next(), met: false }, end = run + length; let kink = w.kink ? -Math.log(1 - R.next()) * w.kink : 1e9, sway = 0, first = true;
    while (run < end) {
      const s = Math.min((3 + .035 * run) * (.7 + .6 * R.next()), 12, end - run), last = Math.exp(-s / 45); if (s < .3) break; sway = sway * last + (w.sway ?? 0) * Math.sqrt(1 - last * last) * R.gauss(); a += turn(w.aim(x, y) - a) * Math.min(1, s / w.home) + w.shake * Math.sqrt(s) * R.gauss() + sway * s; if ((kink -= s) < 0) { a += (R.next() < .5 ? -1 : 1) * (.04 + .16 * R.next()); kink = -Math.log(1 - R.next()) * w.kink!; }
      let nx = x + s * Math.cos(a), ny = y + s * Math.sin(a); const t = this.meet(x, y, nx, ny, first ? .35 : 0); if (t < 1) { nx = x + (nx - x) * t; ny = y + (ny - y) * t; c.met = true; } run += s * Math.min(t, 1); c.x.push(nx); c.y.push(ny); c.run.push(run); x = nx; y = ny; first = false; if (c.met || inset(x, y) < 5) break;
    }
    return c;
  }
  /** How far along the way from 0 to 1 the first crack lies, 1 = the way is free. Closer than `skip` mm is the crack it comes from. */
  private meet(x0: number, y0: number, x1: number, y1: number, skip: number) {
    let best = 1; const dx = x1 - x0, dy = y1 - y0, l = Math.hypot(dx, dy), L = this.lines, i0 = Math.floor((Math.min(x0, x1) - BOX[0]) / CELL), i1 = Math.floor((Math.max(x0, x1) - BOX[0]) / CELL), j0 = Math.floor((Math.min(y0, y1) - BOX[1]) / CELL), j1 = Math.floor((Math.max(y0, y1) - BOX[1]) / CELL);
    for (let j = j0; j <= j1; j++) for (let i = i0; i <= i1; i++) for (const k of this.near.get(j * COLUMNS + i) ?? []) { const ax = L[k], ay = L[k + 1], ex = L[k + 2] - ax, ey = L[k + 3] - ay, D = dx * ey - dy * ex; if (Math.abs(D) < 1e-9) continue; const t = ((ax - x0) * ey - (ay - y0) * ex) / D, u = ((ax - x0) * dy - (ay - y0) * dx) / D; if (u < -.01 || u > 1.01 || t * l < skip + .02 || t >= best) continue; if (L[k + 4] < this.stars.length - 1 && this.pass(k)) continue; best = t; }
    return best;
  }
  /** Lies this older piece in the other one of the two panes? */
  private pass(k: number) { return (Math.imul(k + 7, 0x9E3779B1) >>> 0) / 4294967296 < this.hard; }
  /** Place and direction at `run` along a crack. */
  private at(c: Crack, run: number): [number, number, number] { let i = 1; while (i < c.run.length - 1 && c.run[i] < run) i++; const dx = c.x[i] - c.x[i - 1], dy = c.y[i] - c.y[i - 1], k = Math.min(1, Math.max(0, (run - c.run[i - 1]) / Math.max(c.run[i] - c.run[i - 1], 1e-6))); return [c.x[i - 1] + dx * k, c.y[i - 1] + dy * k, Math.atan2(dy, dx)]; }
  /** Where a crack leaves the circle of radius q, −1 = nowhere. */
  private cut(c: Crack, cx: number, cy: number, q: number) { let b = Math.hypot(c.x[0] - cx, c.y[0] - cy); for (let i = 1; i < c.x.length; i++) { const d = Math.hypot(c.x[i] - cx, c.y[i] - cy); if (b <= q && d > q) return c.run[i - 1] + (c.run[i] - c.run[i - 1]) * (q - b) / (d - b); b = d; } return -1; }

  /** How the pieces of glass between the cracks lie, one row of texels after the other, 1 mm each: which way a ray is turned aside there (x, y, 1 = most), how much of the piece is crushed to powder, way of the cracks up to there (1 = TILES). Large pieces far away keep still. */
  tiles(star: number): Int8Array<ArrayBuffer> {
    const S = this.stars[star], N = TILES, L = this.lines, x0 = Math.round(S.x) - N / 2, y0 = Math.round(S.y) - N / 2, of = new Int32Array(N * N), out = new Int8Array(N * N * 4), stack = new Int32Array(N * N), R = new Random(star + 5), WALL = -1;
    for (let k = 0; k < L.length; k += 5) { const l = Math.hypot(L[k + 2] - L[k], L[k + 3] - L[k + 1]), n = Math.ceil(l / .45); for (let i = 0; i <= n; i++) { const u = Math.floor(L[k] + (L[k + 2] - L[k]) * i / n - x0), v = Math.floor(L[k + 1] + (L[k + 3] - L[k + 1]) * i / n - y0); if (u >= 0 && v >= 0 && u < N && v < N) of[v * N + u] = WALL; } }
    const lie: number[][] = [[0, 0, 0, 0]]; let last = 0;
    for (let i = 0; i < N * N; i++) {
      if (of[i]) continue; let n = 0, sx = 0, sy = 0, cells = 0, open = false; const id = ++last; stack[n++] = i; of[i] = id;
      while (n) { const q = stack[--n], u = q % N, v = (q - u) / N; sx += u; sy += v; cells++; if (!u || !v || u === N - 1 || v === N - 1) open = true; if (u && !of[q - 1]) { of[q - 1] = id; stack[n++] = q - 1; } if (u < N - 1 && !of[q + 1]) { of[q + 1] = id; stack[n++] = q + 1; } if (v && !of[q - N]) { of[q - N] = id; stack[n++] = q - N; } if (v < N - 1 && !of[q + N]) { of[q + N] = id; stack[n++] = q + N; } }
      if (open || cells > 5000) { lie.push(lie[0]); continue; } const dx = sx / cells - N / 2, dy = sy / cells - N / 2, far = Math.hypot(dx, dy), k = (.4 + .6 * S.force) * Math.exp(-far / (10 + 20 * S.force)), a = TAU * R.next(), b = .8 * Math.sqrt(R.next()), white = Math.exp(-((far / (S.core * (.6 + .5 * R.next()))) ** 2)); lie.push([k * (.45 * dx / Math.max(far, 1) + b * Math.cos(a)), k * (.45 * dy / Math.max(far, 1) + b * Math.sin(a)), white, Math.min(1, far / N)]);
    }
    // the cracks themselves lie like the piece next to them
    for (let i = 0; i < N * N; i++) { let q = of[i]; if (q === WALL) { q = 0; for (const d of [1, N, -1, -N, N + 1, -N - 1, 2, 2 * N]) { const o = of[i + d]; if (o > 0) { q = o; break; } } } const t = lie[q]; for (let k = 0; k < 4; k++) out[i * 4 + k] = Math.round(t[k] * 127); } return out;
  }

  /** A finished crack: into the list for the picture, and into the way of all that come after it. */
  private put(c: Crack, star: number) {
    const n = c.x.length - 1, L = this.lines, end = c.run[n], way = (i: number) => Math.atan2(c.y[i + 1] - c.y[i], c.x[i + 1] - c.x[i]), bend = (i: number) => i <= 0 || i >= n ? 0 : Math.max(-1, Math.min(1, Math.tan(turn(way(i) - way(i - 1)) / 2))), thin = (i: number) => .25 + .75 * Math.sqrt(Math.max(0, 1 - (c.run[i] - c.run[0]) / Math.max(end - c.run[0], 1e-6))), gap = (i: number) => c.gap * thin(i); this.stars[star].way = Math.max(this.stars[star].way, end);
    for (let i = 0; i < n; i++) {
      const k = L.length, x0 = c.x[i], y0 = c.y[i], x1 = c.x[i + 1], y1 = c.y[i + 1]; if (Math.hypot(x1 - x0, y1 - y0) < 1e-3) continue; L.push(x0, y0, x1, y1, star); this.pieces.push(x0, y0, x1, y1, c.run[i], gap(i), gap(i + 1), bend(i), bend(i + 1), c.deep * thin(i + 1), c.seed, star);
      for (let v = Math.floor((Math.min(y0, y1) - BOX[1]) / CELL); v <= Math.floor((Math.max(y0, y1) - BOX[1]) / CELL); v++) for (let u = Math.floor((Math.min(x0, x1) - BOX[0]) / CELL); u <= Math.floor((Math.max(x0, x1) - BOX[0]) / CELL); u++) { const q = v * COLUMNS + u, l = this.near.get(q); if (l) l.push(k); else this.near.set(q, [k]); }
    }
  }
}
