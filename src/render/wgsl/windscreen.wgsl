// The wet windscreen in the layer of the car. In front of it: shared code, car_common, the glass shader of src/rain (group 2), the constants PANE_LO and PANE_SIZE.
struct PaneOut { @builtin(position) pos: vec4f, @location(0) p: vec3f, @location(1) uv: vec2f, @location(2) rel: vec3f }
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
