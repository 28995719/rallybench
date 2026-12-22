/** Maps between the windscreen, its unrolled plane (millimetres) and the sweep plane of the wiper. The numbers come from pipeline/rain/surface.py. */
import data from './surface.json';

interface Poly { kind: string; c: number[][] }
export const SURFACE = data;
/** part of the unrolled plane that the simulation covers, mm: x0, y0, x1, y1 */
export const BOX = data.box as [number, number, number, number];

const evalPoly = (p: Poly, a: number, b: number) => {
  const q = p.kind === 'full' ? a : a * a; let s = 0;
  for (let i = p.c.length - 1; i >= 0; i--) { let r = 0; for (let j = p.c[i].length - 1; j >= 0; j--) r = r * b + p.c[i][j]; s = s * q + r; }
  return p.kind === 'odd' ? s * a : s;
};
const [SX, SY] = data.scale;
/** u −1…1, v 0…1 → plane, mm */
export const planeOfUv = (u: number, v: number): [number, number] => [evalPoly(data.xy[0], u, v), evalPoly(data.xy[1], u, v)];
export const uvOfPlane = (x: number, y: number): [number, number] => [evalPoly(data.uv[0], x / SX, y / SY), evalPoly(data.uv[1], x / SX, y / SY)];
/** plane → car space, m */
export const carOfPlane = (x: number, y: number): [number, number, number] => data.pos.map(p => evalPoly(p, x / SX, y / SY)) as [number, number, number];
export const normalOfPlane = (x: number, y: number): [number, number, number] => data.n.map(p => evalPoly(p, x / SX, y / SY)) as [number, number, number];
/** radius (mm) and angle of the wiper → plane, mm */
export const planeOfSweep = (r: number, angle: number): [number, number] => { const p = r * Math.sin(angle), q = r * Math.cos(angle); return [evalPoly(data.unsweep[0], p / SX, q / SY), evalPoly(data.unsweep[1], p / SX, q / SY)]; };

const f = (x: number) => { const s = Number(x.toPrecision(8)).toString(); return /[.e]/.test(s) ? s : s + '.0'; };
const horner = (c: number[], v: string) => { let n = c.length; while (n > 1 && Math.abs(c[n - 1]) < 1e-9) n--; let s = f(c[n - 1]); for (let i = n - 2; i >= 0; i--) s = `(${s} * ${v} + ${f(c[i])})`; return s; };
const wgslPoly = (p: Poly) => { const q = p.kind === 'full' ? 'a' : 'q'; let s = horner(p.c[p.c.length - 1], 'b'); for (let i = p.c.length - 2; i >= 0; i--) s = `(${s} * ${q} + ${horner(p.c[i], 'b')})`; return p.kind === 'odd' ? `a * ${s}` : s; };
const fn = (name: string, polys: Poly[], arg: string, a: string, b: string) => `fn ${name}(${arg}) -> vec${polys.length}f { let a = ${a}; let b = ${b}; let q = a * a; return vec${polys.length}f(${polys.map(wgslPoly).join(', ')}); }\n`;
const M = 'm: vec2f', A = `m.x * ${f(1 / SX)}`, B = `m.y * ${f(1 / SY)}`;

/** WGSL functions; m = place in the unrolled plane in mm, t = texture coordinates of WS_GLASS (0…1, v = 0 at the bottom). */
export const SURFACE_WGSL = [
  fn('ws_plane', data.xy, 't: vec2f', 't.x * 2.0 - 1.0', 't.y'),
  fn('ws_uv', data.uv, M, A, B), fn('ws_sweep', data.sweep, M, A, B), fn('ws_unsweep', data.unsweep, 'm: vec2f', A, B), fn('ws_pos', data.pos, M, A, B), fn('ws_ex', data.ex, M, A, B), fn('ws_ey', data.ey, M, A, B), fn('ws_n', data.n, M, A, B),
  /* distance to the edge of the pane, mm; the water ends at the lip of the rubber */
  `fn ws_inset(m: vec2f) -> f32 { let w = ws_uv(m); let v = w.y; let h = vec2f((1.0 - abs(w.x)) * (${f(data.pane.halfWidth[0] * 1e3)} + ${f(data.pane.halfWidth[1] * 1e3)} * v), min(v, 1.0 - v) * ${f(data.pane.height * 1e3)}); let c = ${f(data.pane.corner * 1e3)}; let k = vec2f(c) - h; return select(min(h.x, h.y), c - length(k), k.x > 0.0 && k.y > 0.0); }\n`,
  `const WS_X0 = vec2f(${f(BOX[0])}, ${f(BOX[1])});\nconst WS_SIZE = vec2f(${f(BOX[2] - BOX[0])}, ${f(BOX[3] - BOX[1])});\nconst WS_SEAL = ${f(data.pane.seal * 1e3)};\nconst WIPER_R0 = ${f(data.wiper.r0)};\nconst WIPER_R1 = ${f(data.wiper.r1)};\nconst WIPER_PARK = ${f(data.wiper.park)};\nconst WIPER_END = ${f(data.wiper.end)};\n`,
].join('');
