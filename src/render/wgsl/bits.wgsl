// Solid bits that a blow throws into the air: sparks, glass, flakes of paint and plastic, splinters, dirt, leaves. Comes after SHARED_GROUND and two numbers of bits.ts (docs/fx.md).
// Nothing is remembered from picture to picture: where a bit is, how it is turned and when it comes to rest follow from its number, its throw and the age of the throw. It flies up to three times, slowed down by the air,
// each flight ends on the ground, then it slides until it lies. So a replay can run in any direction and stand still.
// Flying bits are drawn over the finished picture (the anti-aliasing would wash them out) with edges and motion blur of their own; what lies on the ground belongs to the world like the road.
struct BitsFrame {
  prevVP: mat4x4f,
  camStep: vec3f, back: f32,        // way of the camera since the last picture, seconds since then
  cam: vec3f, gain: f32,            // place of the main camera, exposure / time since the last picture
  size: vec4f,                      // picture that the flying ones are drawn into: width, height, 1 / both
  inner: vec4f,                     // size of the depth of the world, near planes of world and bonnet
  total: u32, shown: u32, room: u32, pad: u32,     // bits and throws of this picture, places per list
  last: vec3f, pad2: u32,           // where the main camera was in the last picture, seen from its place now
}
struct Throw {
  at: vec3f, force: f32,            // place in the world
  vel: vec3f, slide: f32,           // speed of the car just before
  n: vec3f, kind: u32,              // away from the obstacle, or out of the car
  along: vec3f, seed: u32,          // level and along the body, forwards when it slides
  span: vec3f, late: f32,           // half of the place where they come from: along, upwards, along n; seconds over which they leave it
  tint: vec3f, own: f32,            // flakes: shares of white, blue and black, the rest is red; lamps: colour of the glass; 1 = dirt that the car has carried along
  ground: vec3f, past: f32,         // for things without a survey: height of the ground below `at`, its slope along x and y; 1 = a trunk or a post, bits fly past it on both sides
  sd: vec4f,                        // place on the stage, sine and cosine of the heading of the road
}
/** A throw in this picture: its number, the number of its first bit, where its survey of the ground begins. */
struct Shown { which: u32, first: u32, land: u32, age: f32 }
struct Bit {
  at: vec3f, kind: u32,             // seen from the main camera
  vel: vec3f, seed: u32,            // speed in the world; sparks: from the head to the tail of the streak
  x: vec3f, curl: f32,              // its long axis; how far it is bent, rad (< 0: like a bridge, > 0: like a cradle)
  z: vec3f, alpha: f32,             // its upper side
  half: vec3f, rough: f32,
  light: vec3f, sun: f32,           // soft light at this place, how much of the sun gets there
  g: vec4f,                         // where the soft light comes from (Soft in light.wgsl)
  color: vec3f, ground: u32,        // way up from the ground where it lies, packed
}

const SPARK = 0u; const CRUMB = 1u; const SHARD = 2u; const PAINT = 3u; const PLASTIC = 4u; const SPLINTER = 5u; const BARK = 6u; const CLOD = 7u; const CHIP = 8u; const LEAF = 9u;
const NOWHERE = 0xffffffffu; const FALL = 9.81;
/** Bent sheets without a thickness that one could see. */
fn is_plate(kind: u32) -> bool { return kind == PAINT || kind == LEAF; }
/** Broken pieces of plastic and bark: a bent sheet with a broken edge all round. */
fn is_piece(kind: u32) -> bool { return kind == PLASTIC || kind == BARK; }
/** Stones and lumps of dirt with sides at all angles. Everything else is a small block. */
fn is_lump(kind: u32) -> bool { return kind == CHIP || kind == CLOD; }
fn rnd(h: u32, k: u32) -> f32 { return hash1(h + k * 7919u); }
/** -1 .. 1, mostly near 0. */
fn sway(h: u32, k: u32) -> f32 { return rnd(h, k) + rnd(h, k + 101u) - 1; }

// ---------------------------------------------------------------- where everything is
@group(1) @binding(0) var<uniform> X: BitsFrame;
@group(1) @binding(1) var<storage, read> throws: array<Throw>;
@group(1) @binding(2) var<storage, read> shown: array<Shown>;
@group(1) @binding(3) var<storage, read> land: array<vec4f>;               // surveys: corner and axis; height, 1 / steps; then height, s, d, softness of LAND_U x LAND_V places
@group(1) @binding(4) var<storage, read_write> made: array<Bit>;
@group(1) @binding(5) var<storage, read_write> lists: array<u32>;          // what lies, what flies, sparks, what lies and throws a shadow
struct Args { vertices: u32, count: atomic<u32>, first: u32, base: u32 }
@group(1) @binding(6) var<storage, read_write> args: array<Args, 4>;
@compute @workgroup_size(1) fn clear_lists() { for (var k = 0; k < 4; k++) { atomicStore(&args[k].count, 0u); } }
fn put(list: u32, i: u32) { lists[list * X.room + atomicAdd(&args[list].count, 1u)] = i; }

struct Ground { z: f32, soft: f32, slope: vec2f, sd: vec2f, inside: bool }
/** The ground at q (level, from the place of the throw). */
fn ground_at(t: Throw, survey: u32, q: vec2f) -> Ground {
  if (survey == NOWHERE) { return Ground(t.ground.x + dot(t.ground.yz, q), 0, t.ground.yz, t.sd.xy + vec2f(dot(q, t.sd.zw), dot(q, vec2f(t.sd.w, -t.sd.z))), true); }
  let H = land[survey]; let K = land[survey + 1]; let e = (t.at.xy - H.xy) + q; let across = vec2f(H.w, -H.z); let g = vec2f(dot(e, H.zw) * K.y, dot(e, across) * K.z); let c = clamp(g, vec2f(0), vec2f(f32(LAND_U) - 1.001, f32(LAND_V) - 1.001));
  let i = vec2u(c); let f = c - vec2f(i); let o = survey + 2 + i.y * LAND_U + i.x; let A = land[o]; let B = land[o + 1]; let C = land[o + LAND_U]; let D = land[o + LAND_U + 1]; let m = mix(mix(A, B, f.x), mix(C, D, f.x), f.y);
  return Ground(m.x + (K.x - t.at.z), m.w, H.zw * (mix(B.x - A.x, D.x - C.x, f.y) * K.y) + across * (mix(C.x - A.x, D.x - B.x, f.x) * K.z), m.yz, all(abs(g - c) < vec2f(.8)));
}

struct Flight { p: vec3f, v: vec3f }
/** Place and speed a seconds later. The air brakes with k per metre of the way, and a fall ends at the speed sqrt(g / k). */
fn fly(p: vec3f, v: vec3f, k: f32, a: f32) -> Flight {
  let s = max(length(v), 1e-4); let q = 1 + k * s * a; let last = sqrt(FALL / k); let g = min(FALL * a / last, 12.0);
  return Flight(p + v * (log(q) / (k * s)) - vec3f(0, 0, (g + log(1 + exp(-2 * g)) - .69314718) / k), v / q - vec3f(0, 0, last * tanh(g)));
}
/** Seconds until it touches the ground: first as if there was no air over level ground, then corrected. */
fn falls(t: Throw, survey: u32, p: vec3f, v: vec3f, k: f32, low: f32) -> f32 {
  let h = max(p.z - ground_at(t, survey, p.xy).z - low, 0); var a = (v.z + sqrt(v.z * v.z + 2 * FALL * h)) / FALL;
  for (var i = 0; i < 5; i++) { let m = fly(p, v, k, a); let g = ground_at(t, survey, m.p.xy); a = clamp(a - (m.p.z - g.z - low) / min(m.v.z - dot(g.slope, m.v.xy), -.4), 0, 8); }
  return a;
}

/** How a bit begins and what it is like. air = drag per metre, low = height of its middle when it lies, spin = rad/s in the first flight. */
struct Start { p: vec3f, v: vec3f, half: vec3f, late: f32, air: f32, bounce: f32, rub: f32, spin: f32, low: f32, curl: f32 }
/** left = angle by which it will still turn; since = seconds since it lies, < 0 while it moves; up = normal of the ground where it will lie. */
struct Pose { p: vec3f, v: vec3f, up: vec3f, left: f32, since: f32, sd: vec2f, height: f32, inside: bool }
fn pose(t: Throw, survey: u32, s: Start, age: f32, h: u32) -> Pose {
  var o: Pose; var p = s.p; var v = s.v; var began = 0.0; var whole = 0.0; var gone = 0.0; var rate = s.spin; var soft = 0.0;
  for (var b = 0u; b < 3u; b++) {
    let a = falls(t, survey, p, v, s.air, s.low); let at = clamp(age - began, 0, a); if (age >= began) { let m = fly(p, v, s.air, at); o.p = m.p; o.v = m.v; }
    whole += rate * a; gone += rate * at; began += a;
    let m = fly(p, v, s.air, a); let g = ground_at(t, survey, m.p.xy); let up = normalize(vec3f(-g.slope, 1)); soft = g.soft; let into = dot(m.v, up); let off = -into * s.bounce * (1 - soft);
    p = vec3f(m.p.xy, g.z + s.low); v = (m.v - up * into) * (1 - mix(s.rub, .9, soft)); if (off < .45 || b == 2u) { break; }
    // the road is rough and throws everything a little to the side
    let side = rnd(h, 30u + b) * 6.2832; v += up * off + vec3f(cos(side), sin(side), 0) * (off * .7 * rnd(h, 34u + b)); rate *= .6;
  }
  let speed = length(v.xy); let way = v.xy / max(speed, 1e-4); let brake = (.55 + 2 * soft) * FALL; let T = speed / brake; let at = clamp(age - began, 0, T); rate *= .5;
  if (age >= began) { let q = p.xy + way * (at * (speed - .5 * brake * at)); o.p = vec3f(q, ground_at(t, survey, q).z + s.low); o.v = vec3f(way * (speed - brake * at), 0); }
  whole += rate * T * .5; gone += rate * at * (1 - .5 * at / max(T, 1e-4)); o.left = whole - gone; o.since = age - began - T;
  let end = ground_at(t, survey, p.xy + way * (.5 * speed * T)); o.up = normalize(vec3f(-end.slope, 1)); o.inside = end.inside; let here = ground_at(t, survey, o.p.xy); o.sd = here.sd; o.height = max(o.p.z - here.z, 0); return o;
}

/** A piece never lies quite flat: by how much it is tilted, rad, and how high its middle is then, so that no end of it is in the ground. */
fn tilt(h: u32) -> f32 { return .18 * rnd(h, 51u); }
fn rests(half: vec3f, h: u32) -> f32 { return half.z + .75 * half.x * tilt(h); }
/** Sizes: many small ones, few large ones (their number falls with s^-p). */
fn grade(r: f32, small: f32, large: f32, p: f32) -> f32 { let e = 1 - p; let a = pow(small, e); return pow(a + r * (pow(large, e) - a), 1 / e); }
/** What a blow squeezes out between car and obstacle goes to both sides and upwards. Neighbours fly together: jet is the same number for a handful of them. */
fn fan(t: Throw, h: u32, jet: u32) -> vec3f { let a = mix(rnd(jet, 20u), rnd(h, 20u), .4) * 2 - 1; let b = mix(rnd(jet, 21u), rnd(h, 21u), .5); return normalize(t.along * (a * 1.8) + vec3f(0, 0, .05 + b) + t.n * (.1 - .6 * t.past + (.5 + .3 * t.past) * rnd(h, 22u))); }

fn start(t: Throw, h: u32, jet: u32) -> Start {
  var s: Start; let r = vec4f(rnd(h, 0u), rnd(h, 1u), rnd(h, 2u), rnd(h, 3u)); let q = vec4f(rnd(h, 4u), rnd(h, 5u), rnd(h, 6u), rnd(h, 7u)); let up = vec3f(0, 0, 1);
  s.p = t.along * ((r.x * 2 - 1) * t.span.x) + up * ((r.y * 2 - 1) * t.span.y) + t.n * (r.z * t.span.z); s.late = t.late * q.x * q.x; let hard = (.9 + 1.2 * sqrt(t.force)) * (.15 + 1.4 * r.w * r.w * r.w);
  switch (t.kind) {
    case CRUMB: {
      // toughened glass, 4 mm thick: hundreds of crumbs that pour out of the frame, a few still hang together
      let pane = cross(t.along, t.n); s.p = t.along * ((r.x * 2 - 1) * t.span.x) + pane * ((r.y * 2 - 1) * t.span.y) + t.n * .03;
      let one = grade(q.y, .0024, .0056, 2.2) * select(1.0, 2.4, rnd(h, 8u) > .955); s.half = vec3f(one * (.8 + .6 * q.z), one * (.7 + .5 * q.w), .0020);
      s.v = t.vel * (.84 + .16 * rnd(h, 9u)) + t.n * (.45 + (.5 + 1.5 * t.force) * r.w * r.w) + t.along * (.8 * sway(h, 10u) + .5 * sway(jet, 11u)) + up * (.7 * sway(h, 12u) + .3);
      s.air = .035 + .05 * q.y; s.bounce = .22 + .24 * q.z; s.rub = .3; s.spin = 12 + 50 * q.w; s.low = s.half.z;
    }
    case SHARD: {
      let one = grade(q.y, .0022, .019, 2.1); s.half = vec3f(one, one * (.35 + .5 * q.z), .0011); s.v = t.vel * (.75 * r.w) + (fan(t, h, jet) + t.n * .5) * (hard * .9);
      s.air = .12; s.bounce = .2 + .2 * q.w; s.rub = .35; s.spin = 10 + 40 * q.w; s.low = s.half.z;
    }
    case PAINT: {
      let one = grade(q.y, .0014, .012, 2.3); s.half = vec3f(one, one * (.3 + .6 * q.z), .0003); s.curl = (.25 + 2.1 * q.w * q.w) * select(1.0, -1.0, rnd(h, 8u) < .5); s.v = t.vel * (.8 * rnd(h, 9u) * rnd(h, 13u)) + fan(t, h, jet) * hard;
      s.air = .35 + .5 * q.x; s.bounce = .1; s.rub = .6; s.spin = 8 + 26 * q.w; s.low = .0008;
    }
    case PLASTIC: {
      // shards of bumper and grille: 3 mm thick, most of them no larger than a fingernail, a few as long as a finger
      let one = grade(q.y, .005, .066, 1.4); s.half = vec3f(one, one * (.32 + .55 * q.z), .0015); s.curl = (.35 + 1.3 * q.x * q.x) * select(1.0, -1.0, rnd(h, 8u) < .55); s.v = t.vel * (.85 * rnd(h, 9u) * rnd(h, 13u)) + fan(t, h, jet) * ((.9 + 1.2 * sqrt(t.force)) * (.3 + 1.1 * r.w * r.w) * (1 - 3.5 * one));
      s.air = .16; s.bounce = .28; s.rub = .4; s.spin = 5 + 17 * q.w; s.low = rests(s.half, h);
    }
    case SPLINTER: {
      // the tree stands still, but the car takes its bark and wood along for a moment
      let one = grade(q.y, .004, .045, 2.0); s.half = vec3f(one, .0007 + .06 * one * (.4 + q.z), 0); s.half.z = s.half.y * (.4 + .5 * q.w); s.v = t.vel * (.45 * rnd(h, 9u) * r.w) + fan(t, h, jet) * (hard * 1.35);
      s.air = .2 + .15 * q.x; s.bounce = .22; s.rub = .5; s.spin = 6 + 22 * q.w; s.low = s.half.z;
    }
    case BARK: {
      let one = grade(q.y, .004, .034, 2.0); s.half = vec3f(one, one * (.3 + .5 * q.z), .0012 + .03 * one); s.curl = (.2 + .8 * q.w) * select(1.0, -1.0, rnd(h, 8u) < .5); s.v = t.vel * (.4 * rnd(h, 9u) * r.w) + fan(t, h, jet) * (hard * 1.1);
      s.air = .3; s.bounce = .12; s.rub = .6; s.spin = 5 + 18 * q.w; s.low = rests(s.half, h);
    }
    case CLOD, CHIP: {
      // dirt out of the wheel arches keeps most of the speed of the car, earth and stone fly to the sides
      let earth = t.kind == CLOD; let one = grade(q.y, .0012, select(.007, .011, earth), 2.8); s.half = one * vec3f(.8 + .5 * q.z, .7 + .4 * q.w, .55 + .35 * q.x);
      s.v = select(t.vel * (.4 * rnd(h, 9u)) + fan(t, h, jet) * (hard * 1.2), t.vel * (.45 + .5 * rnd(h, 9u)) + vec3f(sway(h, 12u), sway(h, 13u), -.4 * r.w) * (.6 + .25 * t.force), t.own > .5);
      s.air = .05 + .06 * q.x; s.bounce = select(.35, .08, earth); s.rub = select(.3, .65, earth); s.spin = 8 + 25 * q.w; s.low = s.half.z * .8;
    }
    default: {
      // leaves that the blow has shaken from the tree
      let one = .012 + .016 * q.y; s.half = vec3f(one, one * (.55 + .25 * q.z), .0004); s.curl = (.2 + 1.1 * q.w) * select(1.0, -1.0, rnd(h, 8u) < .5); s.v = vec3f(sway(h, 12u), sway(h, 13u), 0) * 1.2;
      s.air = 3.2 + 2.6 * q.x; s.bounce = 0; s.rub = .9; s.spin = 3 + 6 * q.w; s.low = .001;
    }
  }
  return s;
}

fn turned(v: vec3f, axis: vec3f, a: f32) -> vec3f { let c = cos(a); return v * c + cross(axis, v) * sin(a) + axis * (dot(axis, v) * (1 - c)); }
const WHITE = vec3f(.50, .495, .475); const BLUE = vec3f(.014, .018, .060); const RED = vec3f(.27, .011, .013); const DIRT = vec3f(.047, .036, .026); const BLACK = vec3f(.018, .018, .019);
/** Colour of a piece and how rough it is. */
fn stuff(t: Throw, h: u32, size: f32) -> vec4f {
  let r = rnd(h, 40u); let own = .78 + .3 * rnd(h, 41u); let m = rnd(h, 42u);
  switch (t.kind) {
    case CRUMB: { return vec4f(.80, .93, .88, .1); }
    case SHARD: { return vec4f(t.tint, .1); }
    case PAINT, PLASTIC: { if (r < t.tint.z + .2 * smoothstep(.02, .05, size)) {   // more of the large shards are black, they come from behind the painted shell
      return vec4f(BLACK * own, .5); } let q = (r - t.tint.z) / (1 - t.tint.z); let c = select(select(RED, BLUE, q < t.tint.x + t.tint.y), WHITE, q < t.tint.x); return vec4f(mix(c * own, DIRT, .35 * m * m), .34); }
    case SPLINTER: { return vec4f(mix(vec3f(.38, .26, .135), vec3f(.21, .125, .065), m) * own, .6); }
    case BARK: { return vec4f(mix(vec3f(.095, .074, .058), vec3f(.045, .036, .031), m) * own, .7); }
    case CLOD: { return vec4f(DIRT * (.6 + .7 * r), .75); }
    case CHIP: { return vec4f(vec3f(.17, .165, .155) * own, .6); }
    default: { return vec4f(select(mix(vec3f(.42, .24, .025), vec3f(.30, .10, .015), r), vec3f(.13, .15, .02), m > .72) * own, .45); }
  }
}

/** Glowing drops of steel. They shoot out of the place of contact, along the gap between car and obstacle: a few fast ones far out, most of them slow and close to it. They cool on their way, bounce once or twice, and some burst into smaller ones. */
fn spark(t: Throw, w: Shown, i: u32, j: u32) {
  let first = j - j % 4u; let h = hash_u(t.seed + j * 131u); let H = hash_u(t.seed + first * 131u); let part = j != first && rnd(h, 1u) < .3; let k = select(h, H, part); let hit = t.slide < 3; let jet = hash_u(t.seed + 55u + (hash_u(k + 3u) % 7u) * 977u);
  var s: Start; s.air = .10 + .2 * rnd(k, 8u); s.bounce = .5; s.rub = .25; s.low = .002;
  // two thirds of them fly in a few jets, the rest anywhere between; seldom downwards, there the road is in the way
  let c = cross(t.along, t.n); let high = c * select(1.0, -1.0, c.z < 0); var turn = select(6.2832 * rnd(jet, 4u) + .45 * sway(k, 4u), 6.2832 * rnd(k, 5u), rnd(k, 18u) < .35); if (sin(turn) < -.35 && rnd(k, 19u) < .7) { turn = -turn; }
  let fast = (.4 + 2.2 * rnd(k, 6u) + 9 * pow(rnd(k, 2u), 6.0)) * sqrt(clamp(t.force / 9, .12, 1.5)); let out = t.along * cos(turn) + high * (.8 * sin(turn)) + t.n * (.4 * rnd(k, 3u) - .45); let away = rnd(k, 7u); s.p = t.along * (cos(turn) * t.span.x * away) + high * (sin(turn) * t.span.y * away) - t.n * .03;
  s.v = select(t.along * (t.slide * (.12 + .75 * rnd(k, 20u))) + (out * .45 + vec3f(0, 0, .2)) * min(fast, 5.0), out * fast + t.vel * (.25 * rnd(k, 20u)), hit);
  var life = .10 + .52 * pow(rnd(k, 9u), 2.0); var age = w.age - t.late * rnd(k, 10u); var size = grade(rnd(k, 11u), .00022, .0008, 2.0); if (age < 0) { return; }
  if (part) { let split = life * (.3 + .5 * rnd(H, 12u)); let m = pose(t, NOWHERE, s, split, H); age -= split; if (age < 0) { return; } s.p = m.p; s.v = m.v * .8 + vec3f(sway(h, 13u), sway(h, 14u), sway(h, 15u) + .2) * 1.8; life = .06 + .14 * rnd(h, 16u); size *= .6; }
  if (age > life) { return; } let now = pose(t, NOWHERE, s, age, h); let was = pose(t, NOWHERE, s, max(age - 1.0 / 90, 0), h); let rel = (t.at - V.cam) + now.p; if (dot(V.forward, rel) < .1) { return; }
  let x = age / life; let heat = rnd(h, 21u); var b: Bit; b.at = rel; b.kind = SPARK; b.vel = was.p - now.p; b.half = vec3f(size); b.color = mix(vec3f(1, .36 + .20 * heat, .06 + .13 * heat), vec3f(1, .24, .03), sqrt(x)); b.light = mix(vec3f(1, .22, .018), vec3f(1, .10, .004), x); b.alpha = (1 - x) * (.7 + 2.6 * heat * (1 - x)); made[i] = b; put(2u, i);
}

@compute @workgroup_size(64) fn move_bits(@builtin(global_invocation_id) id: vec3u) {
  let i = id.x; if (i >= X.total) { return; } var lo = 0u; var hi = X.shown; while (hi - lo > 1u) { let m = (lo + hi) / 2u; if (shown[m].first <= i) { lo = m; } else { hi = m; } }
  let w = shown[lo]; let t = throws[w.which]; let j = i - w.first; if (t.kind == SPARK) { spark(t, w, i, j); return; }
  let h = hash_u(t.seed + j * 131u); let s = start(t, h, hash_u(t.seed + 77u + (j / 9u) * 977u)); let age = w.age - s.late; if (age < 0) { return; } let m = pose(t, w.land, s, age, h); if (!m.inside) { return; }
  let rel = (t.at - V.cam) + m.p; for (var k = 0; k < 6; k++) { if (dot(V.planes[k].xyz, rel) + V.planes[k].w < -.12 - .1 * length(rel) * f32(m.since >= 0)) { return; } }   // what lies is drawn one picture later, when the camera has turned
  var b: Bit; b.at = rel; b.vel = m.v * f32(m.since < 0); b.kind = t.kind; b.seed = h; b.half = s.half; b.curl = s.curl; b.alpha = 1 - smoothstep(.06, .25, m.since);
  // it lies as the ground lets it, on a rough road never quite flat; before that it has turned about one axis
  let lean = rnd(h, 50u) * 6.2832; let up = normalize(m.up + vec3f(cos(lean), sin(lean), 0) * tilt(h)); let a = rnd(h, 52u) * 6.2832; let u = basis(up); let x = u[0] * cos(a) + u[1] * sin(a);
  let axis = normalize(vec3f(sway(h, 53u), sway(h, 54u), .5 * sway(h, 55u)) + cross(vec3f(0, 0, 1), s.v) * .06 + 1e-4); b.x = turned(x, axis, -m.left); b.z = turned(up, axis, -m.left);
  // soft light of the wood; on the ground it follows the shade that is baked into the road. Close to the lamps of the car it is limited, or the bits would be blinding
  let c = soft_fetch(m.sd, max(m.height, .03)); let near = 1 - smoothstep(.1, .5, m.height); let level = lum(c.e) * (1 + c.g.z + c.g.w * .6667); let here = clamp(lum(ground_light(m.sd, 0)) / max(level, 1e-5), .35, 1.5) * beside_sky(rel);
  b.light = c.e * mix(1, here, near) * (1 + vec3f(c.tint.x, 0, c.tint.y) * .6); let lamps = beside_lamps(rel, vec3f(0, 0, 1), 1); b.light += lamps * min(1, .3 / max(lamps.r, 1e-4)); b.g = c.g; b.sun = sun_visible_vertex(rel); let mat = stuff(t, h, s.half.x); b.color = mat.rgb; b.rough = mat.a; b.ground = pack2x16snorm(m.up.xy); made[i] = b;
  // it is drawn with the world from the moment it lies, and over the picture until the anti-aliasing has got used to it
  if (m.since >= 0) { put(0u, i); if (is_piece(t.kind) && s.half.x > .005 && dot(rel, rel) < 625) { put(3u, i); } } if (m.since < .25) { put(1u, i); }
}

// ---------------------------------------------------------------- how they look
@group(2) @binding(0) var<uniform> Y: BitsFrame;
@group(2) @binding(1) var<storage, read> bits: array<Bit>;
@group(2) @binding(2) var<storage, read> order: array<u32>;
@group(2) @binding(3) var worldDepth: texture_depth_2d;
@group(2) @binding(4) var frontDepth: texture_depth_2d;

struct BitOut {
  @builtin(position) pos: vec4f,
  @location(0) rel: vec3f, @location(1) n: vec3f,
  @location(2) at: vec3f,                             // plates: place on it, metres; blocks: z = 0 at the outline, 1 in the middle
  @location(3) @interpolate(flat) id: u32,
  @location(4) @interpolate(flat) cover: f32,         // share of what is drawn that the bit really covers
  @location(5) @interpolate(flat) fog: vec4f, @location(6) @interpolate(flat) dist: f32,
}
struct Corner { o: vec3f, n: vec3f, at: vec3f }
/** A bit of the last picture, seen from the camera of this view. */
fn earlier(b: Bit) -> vec3f { return b.at + Y.last + (Y.cam - V.cam); }
/** How a piece is bent: height of the middle of the sheet = high + q.x x² + q.y y² + q.z x y; lo, hi = the lowest and the highest place. */
struct Bend { q: vec3f, high: f32, lo: f32, hi: f32 }
fn bend(b: Bit) -> Bend {
  // a shell is bent in both directions and a little twisted, bark is a part of a trunk
  let r = rnd(b.seed, 61u); let k = abs(b.curl) * .25 / b.half.x; var q = vec3f(k, k * 1.3 * r, 0); if (b.kind == BARK) { q = vec3f(k * .2, k * 2.5, 0); } q.z = (rnd(b.seed, 62u) * 2 - 1) * 1.5 * sqrt(q.x * q.y); let H = b.half.xy; let top = q.x * H.x * H.x + q.y * H.y * H.y;
  if (b.curl < 0) { return Bend(-q, .7 * top, -.3 * top - b.half.z, .7 * top + b.half.z); } return Bend(q, 0, -b.half.z, top + b.half.z);
}
/** Corners of the outline of a block, one after the other: which axes are turned round. */
fn ring(k: u32) -> vec3f { return select(vec3f(1), vec3f(-1), (vec3u(0x23u, 0x0eu, 0x38u) >> vec3u(k)) % vec3u(2) == vec3u(1)); }
/** One of 18 corners, seen from the middle of the bit. Plates: three pieces of an arc. Blocks, and the boxes around the pieces: the three sides that look at the camera, as a fan around the nearest corner. */
fn corner(b: Bit, i: u32) -> Corner {
  var c: Corner; let y = cross(b.z, b.x);
  if (is_plate(b.kind)) {
    let q = vec2f(f32((0x32u >> (i % 6u)) & 1u), f32((0x2cu >> (i % 6u)) & 1u)); let u = (f32(i / 6u) + q.x) / 1.5 - 1; let w = q.y * 2 - 1; let k = max(abs(b.curl) * .5, .02); let R = b.half.x / k; let f = u * k; let bridge = b.curl < 0;
    c.o = b.x * (R * sin(f)) + y * (w * b.half.y) + b.z * (R * select(1 - cos(f), cos(f) - cos(k), bridge)); c.n = b.z * cos(f) - b.x * (sin(f) * select(1.0, -1.0, bridge)); c.at = vec3f(u * b.half.x, w * b.half.y, 0); return c;
  }
  var H = b.half; var middle = 0.0; let piece = is_piece(b.kind); if (piece) { let w = bend(b); H.z = (w.hi - w.lo) * .5; middle = (w.hi + w.lo) * .5; }
  let s = select(vec3f(-1), vec3f(1), vec3f(dot(b.at, b.x), dot(b.at, y), dot(b.at, b.z) + middle) < vec3f(0)); var e = s; let k = i / 3u;
  switch (i % 3u) { case 0u: { c.at.z = 1; } case 1u: { e *= ring(k); } default: { e *= ring((k + 1u) % 6u); } } c.n = b.z; if (piece || is_lump(b.kind)) { c.o = b.x * (e.x * H.x) + y * (e.y * H.y) + b.z * (e.z * H.z + middle); return c; }
  // no two blocks alike: every corner is pushed in by its own share; splinters run out to a point
  let n = u32(e.x > 0) + 2u * u32(e.y > 0) + 4u * u32(e.z > 0); var p = e * (1 - vec3f(rnd(b.seed, 60u + n), rnd(b.seed, 70u + n), rnd(b.seed, 80u + n)) * vec3f(.55, .55, .3)); if (b.kind == SPLINTER) { let thin = select(.12, .75, e.x > 0); p = vec3f(e.x * (1 - .3 * rnd(b.seed, 60u + n)), e.y * thin, e.z * thin); }
  p *= H; c.o = b.x * p.x + y * p.y + b.z * p.z; return c;
}

/** Half sizes on the picture, and by how much they have to grow: nothing gets smaller than a pixel, or it would flicker; then it covers only a part of what is drawn. */
struct Extent { k: vec2f, size: vec2f, cover: f32 }
fn at_least(b: Bit, least: f32) -> Extent {
  let y = cross(b.z, b.x); var H = b.half; if (!is_plate(b.kind) && !is_piece(b.kind)) { H.z = b.half.z; } else { H.z = max(H.z, b.half.x * abs(b.curl) * .125); } let e = vec2f(abs(dot(b.x, V.right)) * H.x + abs(dot(y, V.right)) * H.y + abs(dot(b.z, V.right)) * H.z, abs(dot(b.x, V.up)) * H.x + abs(dot(y, V.up)) * H.y + abs(dot(b.z, V.up)) * H.z) * .85;
  let k = max(vec2f(1), least / max(e, vec2f(1e-6))); return Extent(k, e * k, 1 / (k.x * k.y));
}
fn stretch(o: vec3f, k: vec2f) -> vec3f { return o + V.right * (dot(o, V.right) * (k.x - 1)) + V.up * (dot(o, V.up) * (k.y - 1)); }

// ---------------------------------------------------------------- broken pieces
/** Where a ray meets a piece: side 1 = upper side, -1 = lower side, 0 = the broken edge, 2 = nowhere. All in the axes of the piece. */
struct Met { t: f32, side: f32, n: vec3f }
const MISS = Met(1e9, 2, vec3f(0, 0, 1));
/** The outline: seven cuts around the middle (normal, distance), and where on its jagged line each of them begins. */
var<private> cuts: array<vec4f, 7>;
fn cut_out(b: Bit) { for (var k = 0u; k < 7u; k++) { let a = (f32(k) + .4 * rnd(b.seed, 90u + k)) * .8975979; let n = vec2f(cos(a), sin(a)) / b.half.xy; let l = length(n); cuts[k] = vec4f(n / l, (.36 + .44 * rnd(b.seed, 100u + k)) / l, 40 * rnd(b.seed, 110u + k)); } }
/** Nothing breaks along a straight line: how far the edge draws back at s metres along the cut. */
fn jag(s: f32, start: f32, size: f32) -> f32 { let x = s / size; return size * (.17 * abs(fract(x * .8 + start) - .5) + .08 * abs(fract(x * 2.9 + start * 3.1) - .5)); }
/** How far a place lies inside of the outline. */
fn inside(p: vec2f, size: f32) -> f32 { var d = 1e9; for (var k = 0; k < 7; k++) { let c = cuts[k]; d = min(d, c.z - jag(dot(p, vec2f(-c.y, c.x)), c.w, size) - dot(p, c.xy)); } return d; }
fn jags(b: Bit) -> f32 { return b.half.y + .2 * b.half.x; }
/** A t² + B t + C = 0, the smaller one first. */
fn roots(A: f32, B: f32, C: f32) -> vec2f { let D = B * B - 4 * A * C; if (D < 0) { return vec2f(1e9); } let q = -.5 * (B + select(-1.0, 1.0, B >= 0) * sqrt(D)); let u = q / A; let v = C / select(q, 1e-9, q == 0); return vec2f(min(u, v), max(u, v)); }
fn meet(o: vec3f, d: vec3f, w: Bend, thick: f32, size: f32) -> Met {
  // height over the middle of the sheet along the ray; the ray is inside of the sheet where this is between -thick and thick, once or twice
  let A0 = -dot(w.q, vec3f(d.xy * d.xy, d.x * d.y)); let A = select(A0, 1e-5, abs(A0) < 1e-5); let B = d.z - dot(w.q, vec3f(2 * o.xy * d.xy, o.x * d.y + o.y * d.x)); let C = o.z - w.high - dot(w.q, vec3f(o.xy * o.xy, o.x * o.y));
  let up = roots(A, B, C - thick); let down = roots(A, B, C + thick); let outer = select(down, up, A > 0); var inner = select(up, down, A > 0); if (outer.x > 1e8) { return MISS; } if (inner.x > 1e8) { inner = outer.yy; }
  for (var k = 0; k < 2; k++) {
    let a = max(select(inner.y, outer.x, k == 0), 0.0); let e = select(outer.y, inner.x, k == 0); if (e <= a) { continue; } var enter = a; var leave = e; var edge = vec2f(0);
    for (var j = 0; j < 7; j++) { let c = cuts[j]; let s0 = dot(d.xy, c.xy); let s = select(s0, 1e-6, abs(s0) < 1e-6); let g = c.z - dot(o.xy, c.xy); let p = o.xy + d.xy * clamp(g / s, a, e); let t = (g - jag(dot(p, vec2f(-c.y, c.x)), c.w, size)) / s; if (s > 0) { leave = min(leave, t); } else if (t > enter) { enter = t; edge = c.xy; } }
    if (enter < leave) { let p = o.xy + d.xy * enter; if (any(edge != vec2f(0))) { return Met(enter, 0, vec3f(edge, 0)); } let side = select(-1.0, 1.0, (A * enter + B) * enter + C > 0); return Met(enter, side, normalize(vec3f(-2 * w.q.xy * p - w.q.z * p.yx, 1)) * side); }
  }
  return MISS;
}
/** A lump: the space between ten planes that stand around it at all angles. */
fn meet_lump(o: vec3f, d: vec3f, b: Bit) -> Met {
  var enter = 0.0; var leave = 1e9; var n = vec3f(0, 0, 1); for (var k = 0u; k < 10u; k++) {
    let z = 1 - (2 * f32(k) + 1) * .1; let a = f32(k) * 2.39996 + 1.2 * rnd(b.seed, 90u + k); let c = vec3f(vec2f(cos(a), sin(a)) * sqrt(1 - z * z), z) / b.half; let s0 = dot(d, c); let s = select(s0, 1e-4, abs(s0) < 1e-4); let t = (.55 + .30 * rnd(b.seed, 100u + k) - dot(o, c)) / s;
    if (s > 0) { leave = min(leave, t); } else if (t > enter) { enter = t; n = c; }
  }
  if (enter >= leave || enter == 0) { return MISS; } return Met(enter, 1, normalize(n));
}
/** Smooth chance on a sheet, 0 .. 1. */
fn patch2(p: vec2f, seed: u32) -> f32 { let i = vec2i(floor(p)); let f = fract(p); let w = f * f * (3 - 2 * f); let h = vec4u(u32(i.x) * 73856093u, u32(i.x + 1) * 73856093u, u32(i.y) * 19349663u, u32(i.y + 1) * 19349663u) + seed; return mix(mix(hash1(h.x ^ h.z), hash1(h.y ^ h.z), w.x), mix(hash1(h.x ^ h.w), hash1(h.y ^ h.w), w.x), w.y); }
/** The way of a ray into the axes of a piece, and back. */
fn into(b: Bit, y: vec3f, v: vec3f) -> vec3f { return vec3f(dot(v, b.x), dot(v, y), dot(v, b.z)); }
/** Light that the piece sends to the camera from the place p (its own axes) of one of its sides. */
fn piece_light(b: Bit, y: vec3f, m: Met, p: vec2f, rel: vec3f) -> vec3f {
  let bark = b.kind == BARK; let painted = lum(b.color) > .021 && !bark; let outer = m.side * b.curl < 0; let own = rnd(b.seed, 63u); var c = b.color; var rough = b.rough; var coat = .7; var n = m.n; let dirt = patch2(p * 260.0, b.seed) * .5 + patch2(p * 700.0, b.seed + 9u) * .5;
  if (m.side == 0) {
    // the fracture is rough and paler than the skin; under the paint it is the plastic of the shell
    c = select(mix(vec3f(.055), vec3f(.13, .13, .127), own) * (.5 + dirt), vec3f(.105, .066, .042) * (.5 + dirt), bark); rough = .8; coat = .15; n = normalize(n + vec3f(0, 0, 1.2 * (dirt - .5)));
  } else if (bark) { if (outer) { c *= .45 + 1.1 * smoothstep(.25, .6, patch2(p * vec2f(110, 420), b.seed)); } else { c = vec3f(.095, .056, .034) * (.6 + .7 * patch2(p * vec2f(60, 900), b.seed)); } rough = .75; coat = .3; }
  else if (outer) { if (painted) { c = mix(c, DIRT, .10 + .70 * smoothstep(.62, .76, dirt)); let bare = smoothstep(.0, .0008, .0042 * patch2(p * 330.0, b.seed + 7u) * patch2(p * 90.0, b.seed + 8u) * 2 - inside(p, jags(b)) + .0002); c = mix(c, vec3f(.035), bare); rough = mix(.3, .6, bare); coat = select(1.0, .5, bare > .5); } else { c *= .8 + .5 * dirt; coat = .35; } n = normalize(n + vec3f(patch2(p * 60.0, b.seed + 3u) - .5, patch2(p * 60.0, b.seed + 5u) - .5, 0) * .3); }
  else {
    // the back of a bumper has ribs
    let a = own * 6.2832; let way = vec2f(cos(a), sin(a)); let s = (fract(dot(p, way) * 52 + own * 9) - .5) * 19; let rib = 1 - smoothstep(1.0, 1.5, abs(s)); c = mix(BLACK, vec3f(.05), own * own) * (.70 + .6 * dirt + .5 * rib); n = normalize(n + vec3f(way * (sign(s) * .9 * smoothstep(.7, 1.0, abs(s)) * rib), 0)); rough = .5; coat = .25;
  }
  return shine(b, b.x * n.x + y * n.y + b.z * n.z, rel, c, rough, coat);
}

fn lump_light(b: Bit, y: vec3f, m: Met, rel: vec3f) -> vec3f { return shine(b, b.x * m.n.x + y * m.n.y + b.z * m.n.z, rel, b.color, b.rough, .5); }

// ---------------------------------------------------------------- light
/** Light from a dull or painted surface with a film of water. coat = how closed and how smooth this film is; 1 = on fresh paint. */
fn shine(b: Bit, n: vec3f, rel: vec3f, c: vec3f, rough: f32, coat: f32) -> vec3f {
  let v = normalize(-rel); let NoV = max(dot(n, v), .03); let e = F.sunColor * (F.sun * b.sun); let l = F.sunDir; let NoL = dot(n, l); let h = normalize(l + v); let NoH = sat(dot(n, h)); let VoH = sat(dot(v, h)); let r = reflect(-v, n);
  let eb = env_brdf(rough, NoV); var o = c * soft_eval(b.light, b.g, n) + soft_eval(b.light, b.g, normalize(mix(r, n, rough * rough))) * (.034 * eb.x + eb.y);
  let f = fresnel1(select(.02, .035, coat == 1), NoV) * coat; o = o * (1 - f) + min(cube_at(rel, r, select(2.6, 1.4, coat == 1)), 4 * b.light) * f;
  if (F.sun > 0 && NoL > 0) { o += e * NoL * (c / PI + fresnel1(.034, VoH) * ggx(NoH, NoL, NoV, max(rough, .3)) + coat * .85 * fresnel1(.02, VoH) * min(ggx(NoH, NoL, NoV, .2), 30)); }
  return o;
}
/** Light that any other bit sends to the camera. n = normal of this side, back = lower side of a plate, face = number of the side. */
fn bit_light(b: Bit, n: vec3f, rel: vec3f, back: bool, face: u32) -> vec3f {
  if (b.kind == CRUMB || b.kind == SHARD) {
    // glass: one side mirrors the sky, the next one shows light that has been bent inside it, another one hardly anything
    let v = normalize(-rel); let NoV = max(dot(n, v), .03); let e = F.sunColor * (F.sun * b.sun); let l = F.sunDir; let NoL = dot(n, l); let NoH = sat(dot(n, normalize(l + v))); let r = reflect(-v, n);
    let f = fresnel1(.042, NoV); let k = rnd(b.seed, 110u + face); let m = rnd(b.seed, 120u + face); var c = soft_eval(b.light, b.g, normalize(vec3f(n.xy * .6, .8))) * b.color * (.035 + .62 * k * k * k) * (1 - f) + cube_at(rel, normalize(r + vec3f(0, 0, .05)), 1.4) * f;
    if (F.sun > 0 && b.sun > 0) { c += e * (min(f * ggx(NoH, max(NoL, .02), NoV, .13) * max(NoL, 0), 1.6) + (.5 * smoothstep(.985, 1.0, dot(normalize(n * (m * 1.4) - l), -v)) + .03 * m) * b.color); } return c;
  }
  let bare = b.kind == PAINT && back; var o = shine(b, n, rel, select(b.color, vec3f(.17, .165, .155), bare), select(b.rough, .6, bare), .7);
  if (b.kind == LEAF && F.sun > 0) { let through = -dot(n, F.sunDir); if (through > 0) { o += F.sunColor * (F.sun * b.sun * through * .25) * b.color * vec3f(1.4, 1.3, .7); } } return o;
}
/** Distance to the edge of an irregular plate, metres, > 0 outside. */
fn outline(p: vec2f, b: Bit) -> f32 {
  let H = b.half.xy; let q = p / H; let small = min(H.x, H.y); if (b.kind == LEAF) { return (length(vec2f(q.x, q.y / max(1 - .45 * q.x * q.x - .25 * q.x, .05))) - 1) * small; }
  var d = max(abs(q.x), abs(q.y)) - 1; for (var k = 0u; k < 5u; k++) { let a = (f32(k) + .9 * rnd(b.seed, 90u + k)) * 1.25664; d = max(d, dot(q, vec2f(cos(a), sin(a))) - .38 - .55 * rnd(b.seed, 96u + k)); } return d * small;
}
/** The bit at this pixel; the derivatives of the place give the normal of the flat sides. */
fn bit_seen(i: BitOut, b: Bit, dx: vec3f, dy: vec3f) -> vec3f {
  let plate = is_plate(b.kind); var n = normalize(i.n); if (!plate) { n = normalize(cross(dx, dy) + vec3f(0, 0, 1e-12)); } let back = dot(n, i.rel) > 0; if (back) { n = -n; }
  let a = abs(vec3f(dot(n, b.x), dot(n, cross(b.z, b.x)), dot(n, b.z))); let face = select(select(2u, 1u, a.y > a.z), 0u, a.x > a.y && a.x > a.z); return bit_light(b, n, i.rel, back && plate, face);
}

// ---------------------------------------------------------------- what lies on the ground, drawn like the road
@vertex fn lying_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) at: u32) -> BitOut {
  var o: BitOut; let id = order[at]; var b = bits[id]; b.at = earlier(b); let c = corner(b, i); let f = at_least(b, max(dot(V.forward, b.at), V.near) * V.tanX * V.size.z * 1.05); o.id = id; o.cover = f.cover; o.rel = b.at + c.o; o.n = c.n; o.at = c.at;
  o.pos = V.viewProj * vec4f(b.at + stretch(c.o, f.k), 1); o.pos.z *= 1.0015 + .005 / o.pos.w;   // a little nearer: the road that is drawn is coarser than the ground that carries the wheels
  if (f.cover < .03) { o.pos = vec4f(0, 0, -1, 1); } return o;
}
/** Noise whose values are spread evenly in every 3 x 3 pixels, the size of the window that the anti-aliasing looks at. */
fn bit_noise(pix: vec2f) -> f32 { let p = floor(pix) + 5.588238 * f32(F.frame & 63u); return fract(52.9829189 * fract(dot(p, vec2f(.06711056, .00583715)))); }
@fragment fn lying_fs(i: BitOut) -> @location(0) vec4f {
  var b = bits[i.id]; let dx = dpdx(i.rel); let dy = dpdy(i.rel); if (i.cover < bit_noise(i.pos.xy)) { discard; }
  if (is_piece(b.kind)) { b.at = earlier(b); cut_out(b); let y = cross(b.z, b.x); let o = into(b, y, i.rel - b.at); let d = into(b, y, normalize(i.rel)); let m = meet(o, d, bend(b), b.half.z, jags(b)); if (m.side > 1) { discard; } return vec4f(piece_light(b, y, m, o.xy + d.xy * m.t, i.rel), 1); }
  if (is_lump(b.kind)) { b.at = earlier(b); let y = cross(b.z, b.x); let m = meet_lump(into(b, y, i.rel - b.at), into(b, y, normalize(i.rel)), b); if (m.side > 1) { discard; } return vec4f(lump_light(b, y, m, i.rel), 1); }
  if (is_plate(b.kind) && outline(i.at.xy, b) > 0) { discard; } return vec4f(bit_seen(i, b, dx, dy), 1);
}

struct ShadeOut { @builtin(position) pos: vec4f, @location(0) rel: vec3f, @location(1) @interpolate(flat) id: u32 }
fn way_up(b: Bit) -> vec3f { let e = unpack2x16snorm(b.ground); return vec3f(e, sqrt(max(1 - dot(e, e), .01))); }
/** The shadow of a piece that lies: a patch of ground as large as the piece and as far as the sun can carry its shadow. */
@vertex fn shade_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) at: u32) -> ShadeOut {
  var o: ShadeOut; let id = order[at]; let b = bits[id]; let mid = earlier(b); let w = bend(b); let up = way_up(b); let e = normalize(b.x - up * dot(b.x, up)); let g = cross(up, e); let q = vec2f(f32((0x32u >> i) & 1u), f32((0x2cu >> i) & 1u)) * 2 - 1; let low = rests(b.half, b.seed); let high = w.hi + low; let l = dot(F.sunDir, up);
  var far = vec3f(0); if (F.sun * b.sun > .02 && l > 0) { far = (up * l - F.sunDir) * (high / max(l, .1)); } let c = q * (b.half.xy + .006 + high) + max(vec2f(dot(far, e), dot(far, g)) * q, vec2f(0)) * q; o.id = id; o.rel = mid - up * low + e * c.x + g * c.y; o.pos = V.viewProj * vec4f(o.rel, 1); o.pos.z *= 1.0012 + .0035 / o.pos.w; if (i > 5u) { o.pos = vec4f(0, 0, -1, 1); } return o;
}
/** How much light is left on the road, for the blending. */
@fragment fn shade_fs(i: ShadeOut) -> @location(0) vec4f {
  var b = bits[i.id]; b.at = earlier(b); cut_out(b); let y = cross(b.z, b.x); let w = bend(b); let o = into(b, y, i.rel - b.at); let up = way_up(b);
  // the sky: hidden by as much as the edge stands over this place
  let d = -inside(o.xy, jags(b)); let H = max(w.high + dot(w.q, vec3f(o.xy * o.xy, o.x * o.y)) - o.z, 0) * .7 + b.half.z * 1.5; let closed = .5 - .5 * d / sqrt(d * d + H * H);
  let soft = lum(soft_eval(b.light, b.g, up)); let direct = lum(F.sunColor) * F.sun * b.sun * max(dot(F.sunDir, up), 0) / PI; var seen = 1.0; if (direct > .02 * soft) { seen = f32(meet(o, into(b, y, F.sunDir), w, b.half.z, jags(b)).side > 1); } return vec4f(0, 0, 0, (soft * (1 - .9 * closed) + direct * seen) / (soft + direct));
}

// ---------------------------------------------------------------- what flies: drawn out along its way during the exposure, and that much thinner
@vertex fn flying_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) at: u32) -> BitOut {
  var o: BitOut; let id = order[at]; let b = bits[id]; let c = corner(b, i); let now = V.viewProjStill * vec4f(b.at, 1); let was = Y.prevVP * vec4f(b.at - b.vel * Y.back + Y.camStep, 1); o.pos = vec4f(0, 0, -1, 1); if (now.w < .12 || was.w < .06) { return o; }
  let px = V.tanX * 2 * Y.size.z * now.w; let f = at_least(b, px * .5); let to = vec2f(.5, -.5) * Y.size.xy; let p = now.xy / now.w; let way = (p - was.xy / was.w) * to * Y.gain; let l = length(way); let e = select(vec2f(1, 0), way / max(l, 1e-4), l > .01);
  // a rim of half a pixel for the soft edge, then the stretch along the way
  let s = stretch(c.o, f.k); let ext = f.size / px; var q = vec2f(dot(s, V.right), -dot(s, V.up)) / px * (1 + .6 / ext); let reach = abs(e.x) * ext.x + abs(e.y) * ext.y; q += e * (dot(q, e) * l / (2 * reach)); q += p * to - way * .5;
  o.pos = vec4f(q / to, .5, 1); o.rel = b.at + c.o; o.n = c.n; o.at = c.at; o.id = id; o.dist = now.w; o.cover = f.cover * b.alpha * reach / (reach + l * .5); let g = fog_between(V.cam, V.cam + b.at); o.fog = vec4f(g.sky + g.sun, g.amount); return o;
}
/** Distance along the view of what stands in the picture here: the world, or the bonnet in front of it. */
fn stands_at(pix: vec2f) -> f32 {
  let uv = pix * Y.size.zw; var z = Y.inner.z / max(textureLoad(worldDepth, vec2i(clamp((uv + V.jitter.xy) * Y.inner.xy, vec2f(0), Y.inner.xy - 1)), 0), 1e-8); let n = textureDimensions(frontDepth); if (n.x > 1u) { z = min(z, Y.inner.w / max(textureLoad(frontDepth, vec2i(uv * vec2f(n)), 0), 1e-8)); } return z;
}
@fragment fn flying_fs(i: BitOut) -> @location(0) vec4f {
  let b = bits[i.id]; let dx = dpdx(i.rel); let dy = dpdy(i.rel); let d = outline(i.at.xy, b); let w = max(fwidth(d), 1e-6); let m = max(fwidth(i.at.z), 1e-4); let stands = stands_at(i.pos.xy);
  let lump = is_lump(b.kind); if (lump || is_piece(b.kind)) {
    // four rays per pixel; neighbours that meet the same side share its light
    if (!lump) { cut_out(b); } let y = cross(b.z, b.x); let w = bend(b); var c = vec3f(0); var n = 0.0; var last = 2.0; var light = vec3f(0);
    for (var k = 0; k < 4; k++) {
      let e = vec2f(.375 - .25 * f32(k), select(-.125, .125, k == 0 || k == 3) * select(1.0, 3.0, k == 1 || k == 2)); let rel = i.rel + dx * e.x + dy * e.y; let o = into(b, y, rel - b.at); let ray = into(b, y, normalize(rel)); var q: Met; if (lump) { q = meet_lump(o, ray, b); } else { q = meet(o, ray, w, b.half.z, jags(b)); }
      if (q.side > 1 || stands < dot(V.forward, rel) - .02) { continue; } let which = q.side + dot(q.n, vec3f(4, 8, 16)) * f32(lump); if (which != last) { last = which; if (lump) { light = lump_light(b, y, q, rel); } else { light = piece_light(b, y, q, o.xy + ray.xy * q.t, rel); } } c += light; n += 1;
    }
    let a = n * .25 * i.cover; if (a < .004) { discard; } return vec4f(mix(c / n, i.fog.rgb, i.fog.a) * a, a);
  }
  var a = select(sat(i.at.z / m), sat(.5 - d / w), is_plate(b.kind)) * i.cover; if (stands < i.dist * .996 - .03) { a = 0; } if (a < .004) { discard; } return vec4f(mix(bit_seen(i, b, dx, dy), i.fog.rgb, i.fog.a) * a, a);
}

// ---------------------------------------------------------------- sparks
/** at = along and across the streak, size = half its length and how wide it is, pixels; its head is white hot, its tail glows out. */
struct SparkOut { @builtin(position) pos: vec4f, @location(0) at: vec2f, @location(1) @interpolate(flat) size: vec2f, @location(2) @interpolate(flat) head: vec3f, @location(3) @interpolate(flat) tail: vec3f, @location(4) dist: f32 }
/** A streak from a (now) to b (pixels, z = distance), px = pixels per metre. least = width of a hair line: hardly any spark is really as wide as a pixel. */
fn streak(a: vec3f, b: vec3f, i: u32, s: Bit, px: f32, least: f32, clear: f32) -> SparkOut {
  let q = vec2f(f32((0x32u >> i) & 1u), f32((0x2cu >> i) & 1u)) * 2 - 1; let way = b.xy - a.xy; let l = length(way); let e = select(vec2f(1, 0), way / max(l, 1e-4), l > .01); let r = s.half.x * px; let w = max(r * .8, least); let at = vec2f(q.x * (l * .5 + w * 3), q.y * w * 3); let p = (a.xy + b.xy) * .5 + e * at.x + vec2f(-e.y, e.x) * at.y;
  let power = s.alpha * min(sqrt(r / w) * 1.6, 1.0) * clear / (1 + l * least / 20); var o: SparkOut; o.pos = vec4f(p, 0, 1); o.at = at; o.size = vec2f(l * .5, w); o.head = s.color * power; o.tail = s.light * power; o.dist = mix(a.z, b.z, q.x * .5 + .5); return o;
}
fn glow(i: SparkOut) -> vec3f { let d = vec2f(max(abs(i.at.x) - i.size.x, 0), i.at.y) / i.size.y; let u = sat(.5 + .5 * i.at.x / max(i.size.x, .3)); return mix(i.head, i.tail, sat(u * 2.2)) * (exp(-.5 * dot(d, d)) * (1 - u) * (1 - .55 * u)); }
@vertex fn spark_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) at: u32) -> SparkOut {
  let b = bits[order[at]]; let head = V.viewProjStill * vec4f(b.at, 1); let tail = V.viewProjStill * vec4f(b.at + b.vel, 1); let old = Y.prevVP * vec4f(b.at + Y.camStep, 1); let to = vec2f(.5, -.5) * Y.size.xy; var o: SparkOut; o.pos = vec4f(0, 0, -1, 1); if (min(head.w, min(tail.w, old.w)) < .1) { return o; }
  let h = head.xy / head.w; let q = tail.xy / tail.w + (old.xy / old.w - h) * Y.gain; o = streak(vec3f(h * to, head.w), vec3f(q * to, tail.w), i, b, Y.size.x / (2 * V.tanX * head.w), Y.size.y / 2400, 1 - fog_between(V.cam, V.cam + b.at).amount); o.pos = vec4f(o.pos.xy / to, .5, 1); return o;
}
@fragment fn spark_fs(i: SparkOut) -> @location(0) vec4f { let c = glow(i) * smoothstep(-.06, .0, stands_at(i.pos.xy) - i.dist); if (c.r < .01) { discard; } return vec4f(c, 0); }
/** The same in the mirror of the wet road, with a place in its depth, or the road would look for them at the distance of the wood behind them. */
@vertex fn spark_mirror_vs(@builtin(vertex_index) i: u32, @builtin(instance_index) at: u32) -> SparkOut {
  let b = bits[order[at]]; let rel = earlier(b); let head = V.viewProj * vec4f(rel, 1); let tail = V.viewProj * vec4f(rel + b.vel, 1); let to = vec2f(.5, -.5) * V.size.xy; var o: SparkOut; o.pos = vec4f(0, 0, -1, 1); if (min(head.w, tail.w) < .1) { return o; }
  o = streak(vec3f(head.xy / head.w * to, head.w), vec3f(tail.xy / tail.w * to, tail.w), i, b, V.size.x / (2 * V.tanX * head.w), .45, 1); o.pos = vec4f(o.pos.xy / to, head.z / head.w, 1); return o;
}
@fragment fn spark_mirror_fs(i: SparkOut) -> @location(0) vec4f { let c = glow(i); if (c.r < .08) { discard; } return vec4f(c, 0); }
