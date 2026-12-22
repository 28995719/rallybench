// Part 3b: clouds after a blow and the steam of the radiator. Nothing is remembered: where a parcel is follows from its number and its age, so a replay can run in any direction.
struct Cloud {
  at: vec3f, age: f32,                        // dust: where it starts, seconds since then. steam: x = seconds since the leak began, y = turning of the car, rad/s, z = size of the leak; age of the youngest parcel
  push: vec3f, spread: f32,                   // dust: speed of the whole cloud, speed at which it opens. steam: w = life of a parcel
  tint: vec3f, area: f32,                     // colour in white light; area that one parcel covers, m2
  high: f32, wet: f32, every: f32, seed: u32, // dust: height of the start over the ground, rain, half width of the start. steam: 1 = seen from the seat, rain, seconds between two parcels
  first: u32, count: u32, number: u32, steam: u32,   // parcels before this cloud, its own ones; dust: how many of a hundred are spray, steam: number of the youngest one since the leak began; 1 = steam
}
@group(1) @binding(1) var<storage, read> clouds: array<Cloud>;

/** Way of something that starts with the speed v and is slowed down by the air, k per metre. */
fn braked(v: vec3f, k: f32, a: f32) -> vec3f { let s = max(length(v), .01); return v * (log(1 + k * s * a) / (k * s)); }

/** The blow presses the air out between car and obstacle, and with it whatever lies there. It comes to rest after a metre or two, hangs there, spreads and sinks. */
fn dust_at(start: vec3f, v: vec3f, sink: f32, ground: f32, r: f32, a: f32) -> vec3f { var p = start + braked(v, 1.5, a) + vec3f(F.wind.xy * (a * .5 * a / (a + .6)), -sink * a * a / (a + .5)); p.z = max(p.z, ground + .3 * r); return stir(p, a, ground, 0); }

/** Upper side of the car at y, along the middle (car space). Behind it the air goes down slowly. */
fn body_top(y: f32) -> f32 { return min(.94 + max(.75 - y, 0) * .62 - max(y - .75, 0) * .10, max(1.42 + min(y + 1.1, 0) * .62, .96 + (y + 1.84) * .25)); }
/** Level vector, turned to the left. */
fn left(v: vec3f, a: f32) -> vec3f { let c = cos(a); let s = sin(a); return vec3f(v.x * c - v.y * s, v.x * s + v.y * c, v.z); }
/** Steam, seen from the place of the car now. Where the car was when the parcel came out follows from its speed and turning now. The car tears it along for a moment, then it stays behind over the bonnet and the roof and rises. gap = how far it keeps away from the body. */
fn steam_way(start: vec3f, jet: vec3f, gap: f32, turn: f32, slow: f32, a: f32) -> vec3f {
  let v = X.carVel; let back = turn * a; let o = F.carX * start.x + F.carY * start.y + F.carZ * start.z;
  var p = left(o, back) - left(v, back * .5) * a + left(v, back) * (.16 * (1 - exp(-a / .16))) + (F.carX * jet.x + F.carY * jet.y) * (.4 * (1 - exp(-a / .4))) + vec3f(F.wind.xy * (a * .55), (jet.z * .55 * (1 - exp(-a / .55)) + .36 * a) * slow);
  let q = vec3f(dot(p, F.carX), dot(p, F.carY), dot(p, F.carZ)); p.z += max(body_top(q.y) + gap - q.z, 0) * (1 - smoothstep(.75, 1.05, abs(q.x))) * smoothstep(.4, .8, F.carZ.z); return p;
}

@compute @workgroup_size(64) fn move_clouds(@builtin(global_invocation_id) id: vec3u) {
  var k = 0u; loop { if (k >= X.jobs.w) { return; } if (id.x < clouds[k].first + clouds[k].count) { break; } k++; } let c = clouds[k]; let j = id.x - c.first;
  if (c.steam == 1u) {
    let a = c.age + f32(j) * c.every; let since = c.at.x - a; if (since < 0 || a >= c.spread) { return; } dice = hash_u(c.seed + (c.number - j) * 2654435761u);
    // out of the grille, over the front edge of the bonnet, out of the gaps beside it; a dented nose sits farther back
    let which = roll(); let side = select(-1.0, 1.0, roll() < .5); var start = vec3f(side * (.10 + .45 * roll()), 1.96, .80); if (which > .55) { start = vec3f(side * .70, 1.15 + .7 * roll(), .90); } else if (which > .38) { start = vec3f(side * .3 * roll(), 2.0, .66); } start.y -= .06 + .18 * c.at.z;
    let jet = vec3f(.35 * gauss(), .25 * gauss() + .2, .75 + .75 * roll()); let gap = .03 + .30 * roll() * roll(); let slow = 1 / (1 + length(X.carVel.xy) / 14); let r = .06 + .25 * sqrt(a);
    let at = steam_way(start, jet, gap + .5 * r, c.at.y, slow, a); let was = steam_way(start, jet, gap + .5 * r, c.at.y, slow, max(a - .012, 0)); let p = stir(F.carPos + at, a * .7, F.carPos.z, 0);
    // it comes in puffs, for ten seconds with force, afterwards it is a thin plume
    let puffs = .7 + .8 * noise2(since * 1.9, side * 3 + floor(which * 3)); let force = smoothstep(0, .6, since) * (.22 + .78 * exp(-since * since / 60)); let fade = smoothstep(0, .07, a) * exp(-a / 1.0) * (1 - smoothstep(c.spread * .55, c.spread, a)); let above = dot(p - F.carPos, F.carZ);
    let w = c.area * max(puffs, .1) * force * fade * exp(.4 * gauss()) * mix(1, .4, c.high * smoothstep(.95, 1.25, above)); put_blob(p, X.carVel + (at - was) / .012, r, w, vec2f(.45, 1.2), above, vec3f(1), 1 + roll()); return;
  }
  dice = hash_u(c.seed + j * 2654435761u); let a = c.age - .10 * roll() * roll(); let water = roll() * 100 < f32(c.number); let life = select(mix(3.2, 2.3, c.wet), 1.0, water) * (.6 + .4 * roll()); if (a <= 0 || a >= life) { return; }
  let turn = 6.2831853 * roll(); let out = vec3f(cos(turn), sin(turn), 0); let fast = c.spread * (.2 + roll()); let ground = c.at.z - c.high; let start = c.at + out * (c.every * sqrt(roll())) - vec3f(0, 0, c.high * mix(.9 * roll(), .95, f32(water))); let v = c.push * (.5 + roll()) + out * (fast * select(1.0, 1.4, water)) + vec3f(0, 0, fast * (.08 + .5 * roll()) * select(1.0, .55, water));      // spray leaves the road low and flat
  let sink = select(.05 + .22 * c.wet, .9, water); let r = select(.08 + .34 * sqrt(a), .05 + .24 * sqrt(a), water); let p = dust_at(start, v, sink, ground, r, a); let vel = (p - dust_at(start, v, sink, ground, r, max(a - .012, 0))) / .012;
  let w = c.area * exp(.5 * gauss()) * smoothstep(0, .05, a) * exp(-a / .95) * (1 - smoothstep(life * .55, life, a)); put_blob(p, vel, r, w, vec2f(.5, 1.8), p.z - ground, select(c.tint * (.85 + .3 * roll()), mix(vec3f(.88), c.tint * .66, roll()), water), 1 + roll());
}
