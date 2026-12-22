// Side windows and rear window when they break: safety glass bursts into small cubes all over, stays in its frame for a while as a dull green mosaic, then falls out but for some crumbs in the seal.
// Plain functions without bindings, for every shader that draws one of these panes. Places in car space at rest, m; on the pane mm. Everything follows from the time since the blow, so a replay may run in any direction.

/** One of the five panes by now. */
struct PaneNow { at: vec3f /* place of the blow */, broken: f32 /* seconds since it burst, < 0 = whole */, out: f32 /* seconds since it fell out, < 0 = still in its frame */, seed: f32, spare: vec2f }

/** Straight edges of what is to be seen of each pane from outside, on the pane in mm: nx, ny, c with nx x + ny y + c = distance inwards. Five each for door, window behind it, rear window; the lower edge first, the last one of the door is the corner of the mirror. */
const PANE_EDGES = array<vec3f, 15>(
  vec3f(-0.0070, 1.0000, -920.0), vec3f(0.0176, -0.9998, 1385.9), vec3f(0.7388, -0.6739, 1053.5), vec3f(-0.9985, 0.0549, 305.5), vec3f(1.0000, 0.0000, 460.0),
  vec3f(-0.0173, 0.9999, -918.1), vec3f(0.9985, -0.0562, -431.3), vec3f(-0.9192, -0.3937, 1580.9), vec3f(-0.0323, -0.9995, 1408.5), vec3f(0.0000, 0.0000, 1000.0),
  vec3f(-1.0000, 0.0000, -12.2), vec3f(0.1636, -0.9866, 572.1), vec3f(1.0000, 0.0000, 542.7), vec3f(0.1636, 0.9866, 572.1), vec3f(0.0000, 0.0000, 1000.0));
/** Mean size of a cube, thickness of the glass, mm. */
const PANE_CUBE = 6.5; const PANE_THICK = 4.0;
/** How much of the light a burst pane gives back: the green of the glass, far less than white paint. */
const PANE_GREEN = vec3f(0.33, 0.385, 0.28);

/** Which pane a place belongs to: 0 and 1 = doors (left, right), 2 and 3 = windows behind them, 4 = rear window. */
fn pane_of(p: vec3f) -> u32 { if (p.y < -1.3 && abs(p.x) < 0.6) { return 4u; } return select(0u, 2u, p.y < -0.43) + select(0u, 1u, p.x > 0.0); }
/** Place on the pane: backwards and up at the sides, down along the slope and to the right at the back. */
fn pane_mm(p: vec3f, which: u32) -> vec2f { return select(vec2f(-p.y, p.z), vec2f(-0.494 * p.y - 0.870 * p.z, p.x), which == 4u) * 1000.0; }
fn pane_normal(which: u32) -> vec3f { return select(vec3f(select(-0.971, 0.971, (which & 1u) == 1u), 0.0, 0.237), vec3f(0.0, -0.844, 0.536), which == 4u); }
fn pane_hash(p: vec2f) -> vec4f { var q = fract(vec4f(p.xyxy) * vec4f(0.1031, 0.1030, 0.0973, 0.1099)); q += dot(q, q.wzxy + 33.33); return fract((q.xxyz + q.yzzw) * q.zywx); }
fn pane_noise(p: vec2f) -> f32 { let i = floor(p); let f = p - i; let u = f * f * (3.0 - 2.0 * f); return mix(mix(pane_hash(i).x, pane_hash(i + vec2f(1.0, 0.0)).x, u.x), mix(pane_hash(i + vec2f(0.0, 1.0)).x, pane_hash(i + vec2f(1.0, 1.0)).x, u.x), u.y); }
/** Distance to the edge of the opening; in the corners, where two edges hold the crumbs, less than it really is. */
fn pane_inset(q: vec2f, which: u32) -> f32 { var sum = 0.0; let first = 5u * (which / 2u); for (var k = first; k < first + 5u; k++) { sum += exp(-dot(PANE_EDGES[k], vec3f(q, 1.0)) / 26.0); } return -26.0 * log(max(sum, 1e-9)); }

/** One cube: own numbers (the first two are its place in the grid), middle, distance of the place asked for to its next side. */
struct PaneCube { own: vec4f, middle: vec2f, seam: f32 }
fn pane_cube(q: vec2f, size: f32, seed: f32) -> PaneCube {
  let g = q / size + floor(seed * 97.0); let c = floor(g); var near = 9.0; var next = 9.0; var a = vec2f(0.0); var b = vec2f(1.0); var o: PaneCube;
  for (var y = -1.0; y < 2.0; y += 1.0) { for (var x = -1.0; x < 2.0; x += 1.0) { let i = c + vec2f(x, y); let h = pane_hash(i); let d = i + 0.5 + (h.xy - 0.5) * 0.72 - g; let l = dot(d, d); if (l < near) { next = near; b = a; near = l; a = d; o.own = h; } else if (l < next) { next = l; b = d; } } }
  o.middle = q + a * size; o.seam = size * dot(0.5 * (a + b), normalize(b - a)); return o;
}
/** Is this cube still in the frame? Out of the place of the blow some are gone at once; the rest falls from there to the edges, but not the crumbs that stick to the seal. */
fn pane_holds(k: PaneCube, s: PaneNow, at: vec2f, which: u32) -> bool {
  let r = distance(k.middle, at); if (r < 9.0 + 16.0 * k.own.z) { return false; } if (s.out < r / 9000.0 + 0.07 * k.own.w) { return true; }
  let n = pane_noise(k.middle / 62.0 + s.seed * 50.0); let fine = pane_noise(k.middle / 19.0 + 9.0); return pane_inset(k.middle, which) < 3.0 + 40.0 * n * n * n + 9.0 * fine * k.own.z;
}

/** The pane at one place, as somebody sees it who looks there. */
struct Crumbs {
  there: bool,      // false = nothing left here: no glass, no drops, no dirt, no lettering
  cracked: bool,    // false = the cracks have not come here yet
  cover: f32,       // how much of the view through the pane is hidden by the broken sides of the cubes
  light: vec3f,     // what these sides give back, 1 = all the light that falls on the pane
  spark: f32,       // the mirror image of the sun in this cube against the mean, seldom and strong
  lean: vec3f,      // how much the face of this cube leans: to be added to the normal
}
/** p = place in car space at rest, to = direction from the eye to it, pixel = width of a pixel there in mm. */
fn pane(p: vec3f, which: u32, s: PaneNow, to: vec3f, pixel: f32) -> Crumbs {
  var o: Crumbs; o.there = true; if (s.broken < 0.0) { return o; }
  let q = pane_mm(p, which); let at = pane_mm(s.at, which); let k = pane_cube(q, PANE_CUBE, s.seed); let r = distance(k.middle, at); if (r > s.broken * 28000.0) { return o; }
  // the view goes on through the glass and leaves it further on: where another cube lies there, a broken side is in between. None of these sides stands quite upright, so some are to be seen from straight ahead too
  let N = pane_normal(which); let a = select(vec3f(0.0, -1.0, 0.0), vec3f(0.0, -0.494, -0.870), which == 4u); let b = select(vec3f(0.0, 0.0, 1.0), vec3f(1.0, 0.0, 0.0), which == 4u); let dt = (to - N * dot(to, N)) / 1.52; let way = vec2f(dot(dt, a), dot(dt, b)) * PANE_THICK / sqrt(max(1.0 - dot(dt, dt), 0.2));
  let l = pane_cube(q + way + (k.own.xy - 0.5) * 2.6, PANE_CUBE, s.seed); let front = pane_holds(k, s, at, which); let back = pane_holds(l, s, at, which); o.there = front || back; o.cracked = true;
  // from far away the grain melts into one calm colour: cubes smaller than a pixel would only flicker
  let calm = smoothstep(0.55, 1.6, pixel / PANE_CUBE); let side = distance(k.middle, l.middle) > 0.01; let slope = dot(q - k.middle, k.own.wz - 0.5) / PANE_CUBE; let step = max(pixel, 0.15); let gap = clamp((0.2 + 0.5 * step - k.seam) / step, 0.0, 1.0) * min(1.0, 0.4 / step);
  let grain = select(0.42 + 0.95 * k.own.z + 0.8 * slope, 0.55 + 1.35 * fract((k.own.z + l.own.z) * 7.31), side) * (1.0 - 0.8 * gap); let crushed = exp(-r * r / 1600.0);
  // along the lower edge the glass catches the light from outside: a thin bright line. Here and there one cube flashes
  let low = dot(PANE_EDGES[5u * (which / 2u)], vec3f(q, 1.0)); let edge = select(0.0, (1.0 - smoothstep(1.5, 3.0 + pixel, low)) * min(1.0, 3.0 / step), dot(to, N) < 0.0); let flash = 1.5 * smoothstep(0.95, 0.99, k.own.w) * smoothstep(-0.1, 0.25, slope) * (1.0 - calm);
  let shine = max(mix(grain, 1.0, calm), 0.08) * (1.0 + 0.7 * crushed) + 1.1 * edge + flash; o.light = mix(PANE_GREEN, vec3f(0.36, 0.38, 0.355), clamp(0.6 * (shine - 1.1), 0.0, 0.8)) * shine; o.cover = mix(select(0.92 + 0.06 * k.own.w, 0.985, side || !front), 0.965, calm);
  let w = k.own.w * k.own.w; o.spark = mix(9.0 * w * w * w * w, 1.0, max(calm, 0.1)); o.lean = (a * (k.own.z - 0.5) + b * (k.own.w - 0.5)) * 0.16 * (1.0 - calm); return o;
}
