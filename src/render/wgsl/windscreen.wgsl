// The wet windscreen in the layer of the car. In front of it: shared code, car_common, the glass shader of src/rain (group 2), the constants PANE_LO and PANE_SIZE.
struct PaneOut { @builtin(position) pos: vec4f, @location(0) p: vec3f, @location(1) uv: vec2f, @location(2) rel: vec3f, @location(3) slope: vec2f /* of the crazed pane where it hangs or its frame is bent */ }
/** Without the jitter of the anti-aliasing: the drops are smooth already, and the picture behind the glass is finished. */
@vertex fn pane_vertex(@location(0) q: vec4f, @location(3) uv: vec2f) -> PaneOut { var o: PaneOut; o.p = PANE_LO + PANE_SIZE * q.xyz; o.rel = to_world(o.p - C.cam); o.pos = V.viewProjStill * vec4f(o.rel, 1); o.uv = uv; return o; }
/** Alpha 0 = "no part of the car": the anti-aliasing of the cabin lets it through as it is. */
@fragment fn pane_fragment(i: PaneOut) -> @location(0) vec4f {
  let to = i.p - C.cam; let n = ws_n(ws_plane(i.uv)); let mirror = inside_mirror(i.p, reflect(normalize(to), n), .04); var s = 0.0;
  if (C.sun > 0) { s = own_shadow(i.p + n * .012, n, i.pos.xy) * sun_visible(i.rel, vec3f(0), i.pos.xy); }
  return vec4f(glass_shade(i.uv, to, i.pos.xy * V.size.zw, mirror, s), 0);
}

/** Seen from outside: forest and sky in the glass, bent by the drops; the cabin shines through. */
@vertex fn shell_vertex(@location(0) q: vec4f, @location(3) uv: vec2f) -> PaneOut { var o: PaneOut; o.p = PANE_LO + PANE_SIZE * q.xyz; o.rel = to_world(o.p - C.cam); o.pos = V.viewProj * vec4f(o.rel, 1); o.uv = uv; return o; }
@fragment fn shell_fragment(i: PaneOut) -> @location(0) vec4f {
  let v = normalize(C.cam - i.p); let m = ws_plane(i.uv); let N = ws_n(m); let w = glass_water(i.uv); let n = normalize(N - ws_ex(m) * w.slope.x - ws_ey(m) * w.slope.y); if (dot(N, v) < 0) { return vec4f(0, 0, 0, .1); }
  let NoV = max(dot(n, v), .05); let f = fresnel1(.04, NoV) * 1.6; var c = outside_mirror(reflect(-v, n), .015 + .12 * w.mist) * sat(f + .03 * w.mist);
  if (C.sun > 0) { let NoL = dot(n, C.sunDir); if (NoL > 0) { c += C.sunColor * C.sun * NoL * sun_visible(i.rel, vec3f(0), i.pos.xy) * f * ggx(sat(dot(n, normalize(C.sunDir + v))), NoL, NoV, .07); } }
  return vec4f(c, 1 - (1 - sat(f)) * (.90 - .12 * w.mist));
}

// ---------------------------------------------------------------- broken: up to four stars, their cracks as thin sheets inside of the glass (src/rain/cracks.ts makes them); then the whole pane is one net of cracks; then it is out
struct Broken {
  star: array<vec4f, 4>,                                                  // middle on the unrolled pane, how far its cracks have run, radius of the crushed glass, all in mm
  count: f32, crazed: f32, out: f32, seed: f32,                           // seconds since the whole pane is crazed and since it fell out, < 0 = not yet
  at: vec2f, sag: f32, fold: f32,                                         // blow that did it, mm; how far the crazed pane hangs inwards there and the upper edge of the frame is bent, m
  bend: array<vec4f, 91>,                                                 // how far the frame has given way: 13 columns, 7 rows over the unrolled pane, m
}
@group(3) @binding(0) var<uniform> B: Broken;
@group(3) @binding(1) var tiles: texture_2d_array<f32>;                    // 1 mm per texel around every star: which way the piece of glass turns a ray aside (xy), crushed to powder, way of the cracks up to there
const TILES = 320.0;
/** The lens is sharp far away and the pane is near: half the width of the blur, as a share of the width of the picture (as GLASS_SOFT for the drops). */
const SOFT = .00055;
const LEAN = .030;                                                         // most that a piece turns a ray aside, rad

struct Tile { lean: vec2f, white: f32 }
fn tile_at(m: vec2f) -> Tile {
  var o: Tile; for (var k = 0u; k < u32(B.count); k++) { let s = B.star[k]; let q = m - s.xy; if (max(abs(q.x), abs(q.y)) > TILES * .5 - 2) { continue; } let t = textureSampleLevel(tiles, linearClamp, q / TILES + .5, k, 0.0); let on = smoothstep(0.0, 25.0, s.z - t.a * TILES); o.lean += t.xy * on; o.white = max(o.white, t.b * on); }
  return o;
}
/** Glass that is crushed to shards of 2 to 3 mm: each one shows another part of the sky, the seams between them are white. e = light on it, mean of all directions. */
fn shards(m: vec2f, e: vec3f) -> vec3f {
  let g = m / 2.7; let c = floor(g); var near = 9.0; var next = 9.0; var own = vec4f(0);
  for (var y = -1.0; y < 2; y += 1) { for (var x = -1.0; x < 2; x += 1) { let h = gw_hash4(c + vec2f(x, y)); let d = length(c + vec2f(x, y) + h.xy - g); if (d < near) { next = near; near = d; own = h; } else { next = min(next, d); } } }
  return e * mix(.95, .22 + 1.05 * own.z * own.z, smoothstep(.0, .3, next - near));
}

/** The crazed pane: pieces as small as gravel where the blow was, ever larger and longer away from it. q = place seen from the blow, mm; the net itself counts in pieces. */
const NET = 11.0; const NET_GROWS = 150.0; const NET_CUBE = 7.5;
fn net_in(q: vec2f) -> vec2f { let r = max(length(q), .01); return q * (NET_GROWS * log(1 + r / NET_GROWS) / (r * NET)); }
fn net_out(g: vec2f) -> vec2f { let r = max(length(g) * NET, .01); return g * (NET * NET_GROWS * (exp(r / NET_GROWS) - 1) / r); }
/** One piece: its numbers and those of its neighbour, its middle seen from the blow, distance to the crack between the two, mm. */
struct Flake { own: vec4f, next: vec4f, middle: vec2f, seam: f32 }
fn flake(q: vec2f) -> Flake {
  let shift = floor(B.seed * 97.0); let g = net_in(q) + shift; let c = floor(g); var near = 9.0; var next = 9.0; var a = vec2f(0); var b = vec2f(1); var o: Flake;
  for (var y = -1.0; y < 2; y += 1) { for (var x = -1.0; x < 2; x += 1) { let i = c + vec2f(x, y); let h = pane_hash(i); let d = i + .5 + (h.xy - .5) * .85 - g; let l = dot(d, d); if (l < near) { next = near; b = a; o.next = o.own; near = l; a = d; o.own = h; } else if (l < next) { next = l; b = d; o.next = h; } } }
  let over = normalize(b - a); let r = max(length(q), .01); let radial = dot(over, q / r); let grows = length(vec2f(radial / (1 + r / NET_GROWS), sqrt(1 - radial * radial) * NET_GROWS * log(1 + r / NET_GROWS) / r)) / NET; o.middle = net_out(g + a - shift); o.seam = dot(.5 * (a + b), over) / grows; return o;
}
/** line = share of the pixel that open cracks fill, milk = crushed small, grain = brightness of this piece, mean 1; lean = how it lies, -1 .. 1. pixel, thin = width of a pixel and of the thinnest crack that is drawn, mm. */
struct Net { there: bool, cracked: bool, crumb: bool /* sticks to the seal when all the rest has gone */, line: f32, milk: f32, grain: f32, lean: vec2f }
fn net(m: vec2f, pixel: f32, thin: f32) -> Net {
  var o: Net; o.there = true; o.grain = 1; if (B.crazed < 0) { return o; } let wave = vec2f(pane_noise(m / 37.0), pane_noise(m / 37.0 + 50.0)) - .5; let f = flake(m - B.at + wave * 16.0); let r = length(f.middle); if (r > B.crazed * 14000.0) { return o; } o.cracked = true; let k = pane_cube(m, NET_CUBE, B.seed);
  if (B.out >= 0) {
    // it falls from the blow to the edges; crumbs stick to the seal, in some places whole tongues of them, more at the bottom; where the frame has folded none
    let edge = ws_inset(k.middle) - WS_SEAL; let c = k.middle - vec2f(0, 395); let along = c / max(max(abs(c.x) / 650.0, abs(c.y) / 395.0), .1); let n = pane_noise(along / 62.0 + B.seed * 50.0); let fine = pane_noise(along / 21.0 + 7.0); o.crumb = B.out > r / 9000.0 + .09 * f.own.w;
    if (o.crumb && ((B.fold > .03 && k.middle.y > 215.0 + 80.0 * n) || edge > 2.0 + 95.0 * n * n * n * n * (.3 + fine) + 9.0 * k.own.z * fine + 16.0 * n * smoothstep(80.0, 15.0, k.middle.y))) { o.there = false; return o; }
  }
  let step = max(pixel, .2); let strong = fract((f.own.z + f.next.z) * 7.31); let calm = smoothstep(.55, 1.6, pixel / NET_CUBE); let wide = max((.18 + .85 * strong * strong * strong) * (.35 + 1.3 * pane_noise(m / 19.0 + 90.0)), thin);
  let line = clamp((wide + .5 * step - f.seam) / step, 0.0, 1.0) * min(1.0, 2.0 * wide / step) * (.35 + .65 * strong); let fine = mix(clamp((.2 + .5 * step - k.seam) / step, 0.0, 1.0) * min(1.0, .4 / step), .1, calm);
  if (o.crumb) { o.line = fine; o.milk = 1; o.grain = .4 + 1.2 * k.own.z; o.lean = k.own.xy - .5; return o; }
  o.milk = clamp(.9 * exp(-r * r / 9000.0) + .7 * smoothstep(.42, .8, pane_noise(m / 88.0 + B.seed * 31.0)) + .8 * strong * exp(-f.seam / 7.0), 0.0, 1.0); o.line = max(line, fine * o.milk);
  o.grain = .62 + .76 * mix(f.own.w, mix(k.own.w, .5, calm), .6 * o.milk); o.lean = (f.own.xy - .5) * 1.6 + (k.own.xy - .5) * (o.milk * (1 - calm)); return o;
}
/** The pane goes with its frame. The crazed one is held by its film alone: it hangs into the cabin where the blow was. */
fn sunk(m: vec2f) -> vec3f {
  let g = clamp((m - BEND_LO) / BEND_STEP, vec2f(0), vec2f(11.999, 5.999)); let c = vec2u(g); let f = g - floor(g); let k = c.y * 13u + c.x; let bend = mix(mix(B.bend[k].xyz, B.bend[k + 1u].xyz, f.x), mix(B.bend[k + 13u].xyz, B.bend[k + 14u].xyz, f.x), f.y);
  let d = m - B.at; return bend + ws_n(m) * (-B.sag * exp(-dot(d, d) / 58000.0) * smoothstep(0.0, 110.0, ws_inset(m)));
}
fn sunk_vertex(q: vec4f, uv: vec2f) -> PaneOut {
  var o: PaneOut; let m = ws_plane(uv); let N = ws_n(m); let x = vec2f(15, 0); o.p = PANE_LO + PANE_SIZE * q.xyz + sunk(m); o.rel = to_world(o.p - C.cam); o.uv = uv; o.slope = vec2f(dot(sunk(m + x) - sunk(m - x), N), dot(sunk(m + x.yx) - sunk(m - x.yx), N)) / .030; return o;
}
fn sunk_normal(m: vec2f, slope: vec2f) -> vec3f { return normalize(ws_n(m) - ws_ex(m) * slope.x - ws_ey(m) * slope.y); }
@vertex fn pane_broken_vertex(@location(0) q: vec4f, @location(3) uv: vec2f) -> PaneOut { var o = sunk_vertex(q, uv); o.pos = V.viewProjStill * vec4f(o.rel, 1); return o; }
@vertex fn shell_broken_vertex(@location(0) q: vec4f, @location(3) uv: vec2f) -> PaneOut { var o = sunk_vertex(q, uv); o.pos = V.viewProj * vec4f(o.rel, 1); return o; }

/** Once the pane has fallen out only this strip along the frame can still hold glass, mm. */
const RIM = 130.0;
/** Crumbs in the frame, seen from the seat; e = light on them. */
fn crumb(i: PaneOut, m: vec2f, d: vec3f, e: vec3f, g: Net) -> vec3f { return mix(gw_look(i.p, normalize(d + (ws_ex(m) * g.lean.x + ws_ey(m) * g.lean.y) * .16), .05) * GLASS_TINT, e * vec3f(.33, .375, .30) * g.grain * (1 - .6 * g.line), .9); }
/** What is left when the pane is out; plain = the picture without glass. */
fn rim(i: PaneOut, m: vec2f, mx: vec2f, my: vec2f, d: vec3f, n: vec3f, plain: vec3f) -> vec3f {
  if (ws_inset(m) > RIM) { return plain; } var e = gw_env(n, 6.0); if (C.sun > 0) { e += C.sunColor * C.sun * (.25 * sun_visible(i.rel, vec3f(0), i.pos.xy)); } var sum = vec3f(0);
  for (var k = 0u; k < 6u; k++) { let r = .8 * sqrt((f32(k) + .5) / 6.0); let a = f32(k) * 2.39996; let g = net(m + mx * (r * cos(a)) + my * (r * sin(a)), .3 * (length(mx) + length(my)), 0.0); if (g.there) { sum += crumb(i, m, d, e, g); } else { sum += plain; } } return sum / 6.0;
}
@fragment fn pane_broken(i: PaneOut) -> @location(0) vec4f {
  let to = i.p - C.cam; let d = normalize(to); let m = ws_plane(i.uv); let mx = dpdx(m); let my = dpdy(m); let pixel = .5 * (length(mx) + length(my)); let n = sunk_normal(m, i.slope); let plain = textureLoad(world, vec2i(i.pos.xy), 0).rgb; if (B.out > .5) { return vec4f(rim(i, m, mx, my, d, n, plain), 0); }
  let mirror = inside_mirror(i.p, reflect(d, n), .04); var s = 0.0; if (C.sun > 0) { s = own_shadow(i.p + n * .012, n, i.pos.xy) * sun_visible(i.rel, vec3f(0), i.pos.xy); }
  let t = tile_at(m); let g = net(m, pixel, 0.0); let aside = (ws_ex(m) * (t.lean.x + g.lean.x * .30) + ws_ey(m) * (t.lean.y + g.lean.y * .30)) * LEAN; let shift = vec2f(dot(aside, GU.right) / GU.tanX, -dot(aside, GU.up) / GU.tanY) * .5 / max(dot(d, GU.forward), .2);
  var c = glass_shade(i.uv, to, i.pos.xy * V.size.zw + shift, mirror, s); let e = gw_env(n, 6.0) + C.sunColor * C.sun * s * .22;
  if (g.crumb) { return vec4f(select(plain, crumb(i, m, d, e, g), g.there), 0); } if (g.cracked) { c = mix(c, gw_look(i.p, d, .5) * GLASS_TINT, .16 + .26 * g.milk); c = mix(c, e * vec3f(.50, .54, .49) * g.grain, clamp(.85 * g.line + .07 + .27 * g.milk, 0.0, .9)); } if (t.white > .01) { c = mix(c, shards(m, e), t.white); } return vec4f(c, 0);
}
@fragment fn shell_broken(i: PaneOut) -> @location(0) vec4f {
  let v = normalize(C.cam - i.p); let m = ws_plane(i.uv); let pixel = .5 * (length(dpdx(m)) + length(dpdy(m))); let N = sunk_normal(m, i.slope); if (B.out > .5 && ws_inset(m) > RIM) { discard; } let g = net(m, pixel, .22 * pixel); if (!g.there) { discard; }
  if (dot(N, v) < 0) { return vec4f(0, 0, 0, .1); } let t = tile_at(m); let w = glass_water(i.uv); let lean = t.lean * .06 + g.lean * .05; let n = normalize(N - ws_ex(m) * (w.slope.x + lean.x) - ws_ey(m) * (w.slope.y + lean.y));
  let NoV = max(dot(n, v), .05); let f = fresnel1(.04, NoV) * 1.6; var c = outside_mirror(reflect(-v, n), .015 + .12 * w.mist) * sat(f + .03 * w.mist); var sun = 0.0; let NoL = dot(n, C.sunDir); if (C.sun > 0 && NoL > 0) { sun = NoL * sun_visible(i.rel, vec3f(0), i.pos.xy) * C.sun; c += C.sunColor * sun * f * ggx(sat(dot(n, normalize(C.sunDir + v))), NoL, NoV, .07); }
  let e = outside_mirror(N, 1.0) + C.sunColor * sun * .3; var a = 1 - (1 - sat(f)) * (.90 - .12 * w.mist); if (g.cracked) { let cover = clamp(.85 * g.line + .42 + .38 * g.milk, 0.0, .97); c = mix(c * .6, e * vec3f(.50, .54, .49) * g.grain, cover); a = mix(a, 1.0, cover); }
  let white = select(t.white, 0.0, B.out > .5); return vec4f(mix(c, shards(m, e) * .8, white), mix(a, 1.0, white));
}

struct PieceIn { @location(0) ends: vec4f, @location(1) a: vec4f /* way of the crack up to here, gap here and there, bend here */, @location(2) b: vec4f /* bend there, depth of the sheet, seed, star */ }
struct PieceOut { @builtin(position) pos: vec4f, @location(0) p: vec3f, @location(1) m: vec2f, @location(2) at: vec3f /* across the crack, way of the crack, gap: mm */, @location(3) rel: vec3f, @location(4) @interpolate(flat) own: vec4f /* across in the plane, width of the sheet as the eye sees it, seed */, @location(5) @interpolate(flat) star: u32 }
/** Every piece is a strip of the pane, wide enough for the sheet as the eye sees it: it stands about upright in the pane, so it looks the wider the more the crack lies across the view. */
fn piece(v: u32, q: PieceIn) -> PieceOut {
  var o: PieceOut; let start = q.ends.xy; let way = q.ends.zw - start; let l = max(length(way), 1e-3); let t = way / l; let s = vec2f(-t.y, t.x); let mid = start + way * .5; let N = ws_n(mid); let to = ws_pos(mid) + sunk(mid) - C.cam; let far = length(to); let d = to / far; let c = dot(d, N);
  let dt = (d - N * c) / 1.52; let k = vec2f(dot(dt, ws_ex(mid)), dot(dt, ws_ey(mid))) / (sqrt(max(1 - dot(dt, dt), .1)) * select(-1.0, 1.0, c > 0)); let wide = (dot(s, k) + (q.b.z - .5) * .5) * q.b.y; let pixel = 2000 * V.tanX * far / V.size.x / max(abs(c), .25); let more = max(q.a.y, q.a.z) * 1.3 + 1.2 * SOFT * V.size.x * pixel;
  let end = (v & 1u) == 1u; let x = select(min(wide, 0.0) - more, max(wide, 0.0) + more, (v >> 1u) == 1u); let y = select(clamp(x * q.a.w, -l * .5, l * .5), l + clamp(-x * q.b.x, -l * .5, l * .5), end); o.star = u32(q.b.w); if (q.a.x >= B.star[o.star].z || o.star >= u32(B.count) || (B.out >= 0 && B.out > distance(mid, B.at) / 9000.0)) { o.pos = vec4f(0, 0, -1, 1); return o; }
  o.m = start + t * y + s * x; o.p = ws_pos(o.m) + sunk(o.m); o.rel = to_world(o.p - C.cam); o.at = vec3f(x, q.a.x + y, mix(q.a.y, q.a.z, sat(y / l))); o.own = vec4f(s, wide, q.b.z); return o;
}
@vertex fn crack_vertex(@builtin(vertex_index) v: u32, q: PieceIn) -> PieceOut { var o = piece(v, q); if (o.pos.z == 0) { o.pos = V.viewProjStill * vec4f(o.rel, 1); } return o; }
@vertex fn crack_shell_vertex(@builtin(vertex_index) v: u32, q: PieceIn) -> PieceOut { var o = piece(v, q); if (o.pos.z == 0) { o.pos = V.viewProj * vec4f(o.rel, 1); } return o; }

/** What lies in the strip: x = share of the pixel in which the faces of the sheet mirror, y = share of the dark gap beside it, z = close to the middle everything is powder. */
struct Sheet { mirror: f32, dark: f32, powder: f32, wall: vec3f }
fn sheet(i: PieceOut, N: vec3f) -> Sheet {
  var o: Sheet; let foot = length(vec2f(dpdx(i.at.x), dpdy(i.at.x))) * SOFT * V.size.x; let star = B.star[i.star]; let left = star.z - i.at.y; if (left <= 0) { return o; } let open = smoothstep(0.0, 40.0, left); let gap = i.at.z * open;
  let run = i.at.y; let seed = i.own.w * 173.0; let slow = gw_noise(vec2f(run / 27.0, seed)); let mid = gw_noise(vec2f(run / 13.0 + 40.0, seed)); let fast = gw_noise(vec2f(run / 4.0 + 90.0, seed));
  let wide = i.own.z * (.45 + .9 * mid); let lo = min(wide, 0.0) - gap * .3; let hi = max(wide, 0.0) + gap * .3; let x = i.at.x; let share = smoothstep(-foot, foot, hi - x) - smoothstep(-foot, foot, lo - x); let beside = smoothstep(-foot, foot, hi + gap - x) - smoothstep(-foot, foot, hi - x);
  o.mirror = share * open * (.30 + .70 * smoothstep(.3, .7, slow)) * mix(1.0, .5, smoothstep(star.w, star.w * 14, run)); o.dark = beside * .7 * open; o.powder = exp(-run / (star.w * 1.5)) * (.4 + .6 * fast);
  // the faces of a crack are not flat: they lean and twist along the way, so the same crack is bright here and dark there
  let S = ws_ex(i.m) * i.own.x + ws_ey(i.m) * i.own.y; let T = cross(N, S); o.wall = normalize(S + N * ((slow - .5) * .9 + (mid - .5) * .25 + (fast - .5) * .1 + (i.own.w - .5) * .5) + T * ((mid - .5) * .4 + (slow - .5) * .4)); return o;
}
@fragment fn crack_fragment(i: PieceOut) -> @location(0) vec4f {
  let N = ws_n(i.m); let q = sheet(i, N); if (q.mirror + q.dark < .004) { discard; } let d = normalize(i.p - C.cam); let c = max(dot(d, N), .05); let dt = (d - N * c) / 1.52; let inside = dt + N * sqrt(1 - dot(dt, dt)); let r = reflect(inside, q.wall); let e = gw_env(N, 6.0); let out = dot(r, N); let t = (r - N * out) * 1.52; let s2 = dot(t, t);
  var light = e * .42; var s = 0.0; if (C.sun > 0) { s = own_shadow(i.p + N * .012, N, i.pos.xy) * sun_visible(i.rel, vec3f(0), i.pos.xy) * C.sun; }
  if (out > 0 && s2 < 1) { let dir = t + N * sqrt(1 - s2); light = mix(light, gw_look(i.p, dir, .3), .8 * smoothstep(1.0, .55, s2)); if (s > 0) { light += C.sunColor * (s * .35 * exp(-(1 - dot(dir, C.sunDir)) * 40.0)); } }
  light = mix(light, e + C.sunColor * (s * .25), q.powder); let refl = min((.045 + .96 * pow(1 - c, 5.0)) * 1.25, 1.0); return vec4f(light * GLASS_TINT * ((1 - refl) * q.mirror) + e * (.05 * q.dark), min(q.mirror + q.dark, 1.0));
}
@fragment fn crack_shell_fragment(i: PieceOut) -> @location(0) vec4f {
  let N = ws_n(i.m); let foot = length(vec2f(dpdx(i.at.x), dpdy(i.at.x))); let q = sheet(i, N); if (q.mirror + q.dark < .004) { discard; } let d = normalize(i.p - C.cam); let c = dot(d, N); if (c > -.02) { discard; } let dt = (d - N * c) / 1.52; let inside = dt - N * sqrt(1 - dot(dt, dt)); let r = reflect(inside, q.wall); let e = outside_mirror(N, 1.0); let out = dot(r, N); let t = (r - N * out) * 1.52; let s2 = dot(t, t);
  var light = e * .7; var s = 0.0; if (C.sun > 0) { s = sun_visible(i.rel, vec3f(0), i.pos.xy) * C.sun; } if (out > 0 && s2 < 1) { let dir = t + N * sqrt(1 - s2); light = mix(light, outside_mirror(dir, .1) * 1.2, .6); if (s > 0) { light += C.sunColor * (s * .35 * exp(-(1 - dot(dir, C.sunDir)) * 40.0)); } }
  // from some metres away a crack is much thinner than a pixel, but it shines: there it stays a thin white line
  light = mix(light, (e + C.sunColor * (s * .25)) * 1.1, max(q.powder, .8 * smoothstep(1.5, 5.0, foot))); let share = 1 - exp(-q.mirror * (1.5 + 1.6 * foot)); return vec4f(light * share, min(share + q.dark * .3, 1.0));
}

// ---------------------------------------------------------------- crumbs of the pane on top of the dashboard and in the gutter in front of the glass: each falls once, in the time that it takes, and stays there. Twelve of them hang together now and then
struct CrumbOut { @builtin(position) pos: vec4f, @location(0) p: vec3f, @location(1) rel: vec3f, @location(2) @interpolate(flat) n: vec3f, @location(3) @interpolate(flat) own: vec2f }
/** Height of the dashboard under the windscreen and of the sheet between glass and bonnet, m (measured on the meshes). */
const GUTTER = .860;
fn dash(x: f32, y: f32) -> f32 { let e = y - .565; return .8735 - select(.36, 1.1, e < 0) * e * e - .008 * x * x; }
fn crumb_at(v: u32, i: u32) -> CrumbOut {
  var o: CrumbOut; let group = pane_hash(vec2f(f32(i / 12u) + B.seed * 61.0, 3.7)); let h = pane_hash(vec2f(f32(i) + B.seed * 61.0, 9.1)); let q = pane_hash(vec2f(f32(i), 21.3)); let clump = group.w < .3; let front = group.w > .78; let turn = 6.2832 * select(h.w, group.z, clump); let half = vec3f(2.4 + 1.8 * h.z, 2.2 + 1.4 * h.w, 2.0) * .001; let cs = vec2f(cos(turn), sin(turn));
  let own = vec2f(-.6 + 1.2 * h.x, .47 + .275 * h.y); let j = f32(i % 12u); let grid = vec2f(j % 4.0 - 1.5 + .5 * (floor(j / 4.0) % 2.0), floor(j / 4.0) - 1.0) * .0066;
  // the place of the pane above it, the time until it lies, a last small hop
  var at = select(own, vec2f(-.56 + 1.12 * group.x, .49 + .24 * group.y) + vec2f(grid.x * cs.x - grid.y * cs.y, grid.x * cs.y + grid.y * cs.x), clump); var high = .868 + (.79 - at.y) * .99; var floor_at = dash(at.x, at.y); if (front) { at.y = .807 + .036 * h.y; high = .93; floor_at = GUTTER; } let m = vec2f(at.x, .79 - at.y) * vec2f(1000.0, 1390.0); let low = floor_at + half.z; let deep = max(high - low, 0.0); let T = sqrt(2 * deep / 9.81); let t = B.out - distance(m, B.at) / 9000.0 - .1 * select(h.z, group.y, clump); if (t < 0 || (front && dot(C.cam - vec3f(0, .79, .868), vec3f(0, .70, .71)) < 0)) { o.pos = vec4f(0, 0, -1, 1); return o; }
  let hop = sat((t - T) / .11); let a = max(1 - t / max(T, .01), 0.0) * (6 + 9 * q.x); let mid = vec3f(at, max(high - 4.905 * t * t, low) + .03 * q.y * hop * (1 - hop));
  let side = v / 6u; let c = v % 6u; let e = vec2f(select(-1.0, 1.0, c == 1u || c == 2u || c == 4u), select(-1.0, 1.0, c == 2u || c == 4u || c == 5u)); let sign = select(-1.0, 1.0, (side & 1u) == 1u); var l = vec3f(e, sign); var n = vec3f(0, 0, sign); if (side / 2u == 1u) { l = vec3f(sign, e); n = vec3f(sign, 0, 0); } else if (side / 2u == 2u) { l = vec3f(e.y, sign, e.x); n = vec3f(0, sign, 0); }
  let tip = vec2f(cos(a), sin(a)); var b = l * half; b = vec3f(b.x, b.y * tip.x - b.z * tip.y, b.y * tip.y + b.z * tip.x); n = vec3f(n.x, n.y * tip.x - n.z * tip.y, n.y * tip.y + n.z * tip.x);
  o.p = mid + vec3f(b.x * cs.x - b.y * cs.y, b.x * cs.y + b.y * cs.x, b.z); o.n = vec3f(n.x * cs.x - n.y * cs.y, n.x * cs.y + n.y * cs.x, n.z); o.rel = to_world(o.p - C.cam); o.own = vec2f(q.z, fract(q.w * 7.0 + f32(side) * .37)); return o;
}
@vertex fn crumb_vertex(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> CrumbOut { var o = crumb_at(v, i); if (o.pos.z == 0) { o.pos = V.viewProj * vec4f(o.rel, 1); } return o; }
fn crumb_light(i: CrumbOut) -> vec3f {
  let v = normalize(C.cam - i.p); let sky = outside_mirror(vec3f(0, .62, .78), 1.0); let up = .35 + .65 * sat(dot(i.n, vec3f(0, .62, .78))); var c = sky * vec3f(.34, .385, .31) * (.35 + 1.0 * i.own.y) * up; c += outside_mirror(reflect(-v, i.n), .1) * fresnel1(.05, max(dot(i.n, v), .05)) * .8;
  if (C.sun > 0) { let L = sat(dot(i.n, C.sunDir)) + .25; c += C.sunColor * (C.sun * own_shadow(i.p + i.n * .004, i.n, i.pos.xy) * sun_visible(i.rel, vec3f(0), i.pos.xy) * L * .12 * (.4 + 3.0 * i.own.y * i.own.y * i.own.y)); } return c;
}
struct CrumbPixel { @location(0) color: vec4f, @location(1) moved: vec2f }
@fragment fn crumb_fragment(i: CrumbOut) -> CrumbPixel { let a = V.viewProjStill * vec4f(i.rel, 1); let b = C.prevClip * vec4f(i.p, 1); return CrumbPixel(vec4f(crumb_light(i), 1), select(vec2f(0), vec2f(a.x / a.w - b.x / b.w, b.y / b.w - a.y / a.w) * .5, b.w > 0)); }
@fragment fn crumb_shell_fragment(i: CrumbOut) -> @location(0) vec4f { return vec4f(crumb_light(i), 1); }
