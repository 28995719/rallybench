/** Cuts of the replay. Before it runs, the whole tape is looked through: which camera really shows the car on every stretch, which long stops nobody wants to see, where slow motion is worth it. */
import type { Solid, Track } from '../world/track.ts';
import { newCarState } from '../physics/state.ts';
import { CHASE, CABIN, SHOTS, STOP, shotPlace, type Shot } from './cameras.ts';
import { clamp, sst } from './mat.ts';
import { FINISH, START } from './stage.ts';
import type { Tape } from './tape.ts';

/** One camera from t0 to t1, seconds on the tape. */
export interface Cut { t0: number; t1: number; shot: Shot }

const STEP = .1, AT_ONE_PLACE = 2.5;
/** Nothing may stand so near in front of a lens, m; and nothing over the car up to the second distance. How far the tripod may be moved along the road for that. */
const CLOSE = 3.2, OVER = 9, MOVES = [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6, 8, -8];

export class Director {
  cuts: Cut[] = []; /** left out: from, to */ holes: [number, number][] = []; /** slow motion: from, to, speed */ slow: [number, number, number][] = [];
  /** where the replay begins and ends on the tape */
  first = 0; end = 0;
  private track: Track; private near: Solid[] = []; private x: number[] = []; private y: number[] = []; private z: number[] = []; private s: number[] = []; private d: number[] = []; private yaw: number[] = []; private p = { x: 0, y: 0, z: 0 };
  constructor(track: Track) { this.track = track; }

  private views: Shot[] | null = null;
  /** The cameras along the stage, every tripod where it has a free view. */
  get shots(): Shot[] { return this.views ??= SHOTS.map(q => q.kind === 'stand' ? this.free(q) : q); }
  /** The camera for a car at the place s, or null behind the last one. */
  shotAt(s: number): Shot | null { return this.shots.find(q => s >= q.from && s < q.to) ?? null; }

  /** Looks through the tape; t0 = when the clock started, stop = the camera behind the finish. */
  plan(tape: Tape, t0: number, stop: Shot = STOP) {
    const n = Math.floor(tape.seconds / STEP) + 1, c = newCarState(), { x, y, z, s, d, yaw } = this; for (const a of [x, y, z, s, d, yaw]) a.length = n; for (let i = 0; i < n; i++) { tape.at(i * STEP, c); x[i] = c.x; y[i] = c.y; z[i] = c.z; s[i] = c.s; d[i] = c.d; yaw[i] = c.yaw; }
    this.cuts = []; this.holes = []; this.slow = []; this.views = null; this.first = Math.max(0, t0 - 2.4); this.end = tape.seconds; const resets = tape.jumps.map(k => tape.timeOf(k)), begin = Math.ceil(this.first / STEP);

    // ---- a car that lies in the ditch for half a minute: one second of it is enough
    for (let a = begin, i = begin + 1; i <= n; i++) {
      const jump = i < n && resets.some(t => t > (i - 1) * STEP && t <= i * STEP); if (i < n && !jump && Math.hypot(x[i] - x[a], y[i] - y[a]) < AT_ONE_PLACE) continue; const from = a * STEP, to = (i - 1) * STEP;
      if (i === n) { if (to - from > 3) this.end = from + 3; } else if (from > t0 && to - from > 3.2) this.holes.push([from + 1.3, jump ? resets.find(t => t > (i - 1) * STEP)! : to - .7]); a = i;
    }

    // ---- cameras along the stage; every reset and every hole is a cut anyway
    const last = Math.min(n, Math.floor(this.end / STEP) + 1), hole = (t: number) => this.holes.some(h => t >= h[0] && t < h[1]), list: { a: number; b: number; shot: Shot; scene: number }[] = [], begins: number[] = [this.first]; let scene = 0, before = false;
    for (let i = begin; i < last; i++) {
      const t = i * STEP, out = hole(t); if (out) { before = true; continue; } const r = resets.find(r => r > t - STEP && r <= t); if (before || r !== undefined) { scene++; begins.push(r ?? this.holes.find(h => h[1] > t - STEP && h[1] <= t)?.[1] ?? t); } before = false;
      const shot = this.shotAt(s[i]) ?? stop, q = list[list.length - 1]; if (q && q.scene === scene && q.shot === shot) q.b = i + 1; else list.push({ a: i, b: i + 1, shot, scene });
    }
    // nobody understands a picture of half a second
    for (let i = 0; i < list.length; i++) { const q = list[i], p = list[i - 1], r = list[i + 1]; if ((q.b - q.a) * STEP >= 1.4) continue; if (p?.scene === q.scene) { p.b = q.b; list.splice(i--, 1); } else if (r?.scene === q.scene) { r.a = q.a; list.splice(i--, 1); } }
    let old = -1; for (const q of list) { const shot = this.choose(q.shot, q.a, q.b), l = this.cuts[this.cuts.length - 1]; if (l && old === q.scene && l.shot === shot) l.t1 = q.b * STEP; else this.cuts.push({ t0: old === q.scene ? q.a * STEP : begins[q.scene], t1: q.b * STEP, shot }); old = q.scene; }
    if (!this.cuts.length) this.cuts.push({ t0: 0, t1: this.end, shot: CHASE });

    // ---- slow motion: the jump, and the worst three knocks against something that stands
    let up = -1; for (const { t, e } of tape.events) { if (e.type === 'liftOff') up = t; if (e.type === 'land' && up >= 0) { if (t - up > .22) this.slow.push([up - .12, t + .4, .42]); up = -1; } }
    const hits = tape.events.filter(q => q.e.type === 'hit' && q.e.strength > .5 && q.e.solid !== undefined && this.track.solids[q.e.solid].kind === 'fixed').sort((p, q) => q.e.strength - p.e.strength).slice(0, 3); for (const h of hits) if (!this.slow.some(q => h.t > q[0] - 1 && h.t < q[1] + 1)) this.slow.push([h.t - .12, h.t + .7, .35]);
  }

  /** The camera at the time t. */
  at(t: number): Cut { const C = this.cuts; let i = 0; while (i < C.length - 1 && t >= C[i + 1].t0) i++; return C[i]; }
  /** Speed of the pictures at the time t: 1, or slower at the great moments. */
  rate(t: number): number { let r = 1; if (this.at(t).shot.kind !== 'cockpit') for (const [a, b, v] of this.slow) if (t > a && t < b) r = Math.min(r, 1 + (v - 1) * clamp(Math.min((t - a) / .10, (b - t) / .22), 0, 1)); return r; }
  /** t, or the other end of the hole when t lies in one. */
  skip(t: number, back: boolean): number { for (const [a, b] of this.holes) if (t >= a && t < b) return back ? a - 1e-3 : b; return t; }

  // ---------------------------------------------------------------- is the car in the picture?
  private choose(shot: Shot, a: number, b: number): Shot {
    if (this.good(shot, a, b)) return shot; const m = Math.min(b - 1, a + Math.round((b - a) * .55)), side = this.d[m] > 0 ? -1 : 1, s = clamp(this.s[m] + 7, 4, this.track.length - 4);
    for (const m of [0, 2, -2, 4, -4]) for (const d of [side * 3.1, -side * 3.1]) { const q: Shot = { name: 'corner', kind: 'stand', from: 0, to: 0, s: clamp(s + m, 4, this.track.length - 4), d, h: 1.35, fov: 30, fov2: 50, near: 9 }; if (this.good(q, a, b) && !this.blocked(q, q.s!, a, b)) return q; }
    return Math.abs(this.d[m]) < 3 && this.cuts[this.cuts.length - 1]?.shot === CHASE ? CABIN : CHASE;
  }

  /** A snow pole or a sign close to the lens spoils the picture: the tripod moves along the road until nothing is in the way. */
  private free(q: Shot): Shot { for (const m of MOVES) if (!this.blocked(q, q.s! + m)) return m ? { ...q, s: q.s! + m } : q; return q; }
  /** The car drives from q.from to q.to on the road, or is at the places a … b of the tape. */
  private blocked(q: Shot, s: number, a = 0, b = 0): boolean {
    const T = this.track, p = this.p, taped = b > a, first = taped ? a : Math.max(q.from, START), end = taped ? b : Math.min(q.to, FINISH + 78), step = taped ? 1 : 1.5; T.toWorld(s, q.d!, p); const cx = p.x, cy = p.y, z = p.z + q.h!, far = (q.near ?? 10) * 3.2; T.solidsNear(cx, cy, OVER, this.near);
    for (const o of this.near) {
      if (o.top < z - .25) continue; const dx = o.x - cx, dy = o.y - cy, l = Math.hypot(dx, dy), wide = o.type === 'sign' || o.type === 'board' ? .38 : Math.max(o.r, .03); if (l > OVER || (l > CLOSE && o.kind === 'fixed')) continue; if (l < .8 + o.r) return true;
      for (let t = first; t < end; t += step) {
        if (taped) { p.x = this.x[t]; p.y = this.y[t]; } else T.toWorld(t, 0, p); const x = p.x - cx, y = p.y - cy, L = Math.hypot(x, y); if (L < 2.5) continue; const along = (x * dx + y * dy) / L, off = Math.abs(x * dy - y * dx) / L - wide; if (along < .15) continue;
        if (l < CLOSE ? off < .12 + along * Math.tan((q.fov + ((q.fov2 ?? q.fov) - q.fov) * sst(far, q.near ?? 10, L)) * Math.PI / 360) : along < L && off < .9 * l / L) return true;
      }
    } return false;
  }

  /** Does this camera show the car from sample a to b: not run over, not behind trunks, not moving through the forest itself? */
  private good(q: Shot, a: number, b: number): boolean {
    if (q.kind === 'cockpit' || q.kind === 'clamp' || q.kind === 'chase') return true; const moves = q.kind === 'ride' || q.kind === 'track'; let hidden = 0;
    for (let i = a; i < b; i++) {
      if (moves && Math.abs(this.d[i]) > 2.9) return false; shotPlace(this.track, q, this.s[i], this.d[i], this.p); const dx = this.p.x - this.x[i], dy = this.p.y - this.y[i], sn = Math.sin(this.yaw[i]), cs = Math.cos(this.yaw[i]);
      if (this.p.z - this.z[i] < 2.2 && Math.abs(dx * cs - dy * sn) < 1.75 && Math.abs(dx * sn + dy * cs) < 3.4) return false; if (q.kind !== 'drone' && this.behind(dx, dy, i)) hidden++;
    } return hidden < (b - a) * .22;
  }
  /** Stands a trunk between the camera (at dx, dy from the car) and the car? */
  private behind(dx: number, dy: number, i: number): boolean {
    const l = Math.hypot(dx, dy); if (l < 4) return false; const ux = dx / l, uy = dy / l; this.track.solidsNear(this.x[i] + dx / 2, this.y[i] + dy / 2, l / 2, this.near);
    for (const o of this.near) { if (o.kind !== 'fixed' || o.top < this.z[i] + 1) continue; const px = o.x - this.x[i], py = o.y - this.y[i], along = px * ux + py * uy; if (along > 1.6 && along < l - .5 && Math.abs(px * uy - py * ux) < o.r + .12) return true; } return false;
  }
}
