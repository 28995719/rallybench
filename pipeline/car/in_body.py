"""The driver as a skeleton, for the animation in the game (src/render/body.ts). Plain Python, after in_atlas.py and before in_pack.py what=pack; needs FILM_DIR (the film's own driver_lib, driver_cloth) and BUILD_DIR.
  grips: how the fingers close around gear knob and handbrake (body_grips.py)
  glove: cloth simulation of the right glove: open hand, fist on the knob, fist on the handbrake (body_glove.py)
  rig:   BUILD_DIR/car_in/body.npz: code = chain and place on it for every point of the driver; rest = the shapes of the 23 steering angles, put back into the pose of the straight wheel, so that the bones of the game can move them;
         extra = the three new shapes of the right glove, the same way; palm = triangles that the film never sees, with a place in the atlas; body.json: numbers of the skeleton (meta block `body` of driver.pack)
  patch: BUILD_DIR/car_in/patch.npz: pieces of the original that the reduced mesh does not have because nothing showed them while both hands were on the wheel (needs red_driver.npz)
Usage: python in_body.py [what=grips,glove,rig,patch]"""
import in_lib as I, numpy as np, json, sys
from in_lib import log


def meta():
    """Right arm; the left one is its mirror image at the opposite steering angle."""
    from body_rig import D, LEG0, FOOT0, S0, XC, PELVIS, NECK, TOOL, OUT
    r = lambda x, n=6: np.round(np.asarray(x, float), n).ravel().tolist(); g = json.load(open(OUT + "/grips.json"))
    def rim(a): R0, t0 = D.hand_local(a); return r(R0, 7) + r(t0) + [round(D.spline(D._A, D.K_SWIVEL, a), 4)] + r(D.shoulder_shift(a))
    def leg(s): H, K, A = LEG0[s]; return dict(hip=r(H), knee=r(K), ankle=r(A), heel=r(FOOT0[s][0]))
    return dict(note="right arm; the left one is its mirror image at the opposite steering angle. rim: 9 numbers of the turn of the hand (row by row) and 3 of the wrist, both as if the steering wheel stood straight, elbow (degrees from hanging down, outwards), 3 of the shoulder (m); one row per steering angle",
                centre=XC, shoulder=r(S0), upper=D.L_UPPER, fore=D.L_FORE, pelvis=r(PELVIS), neck=r(NECK), wheel=dict(at=r(D.hp.WHEEL_C), axis=r(-D.WA, 7)), angles=list(D.ANGLES), rim=[rim(a) for a in D.ANGLES],
                tools={n: dict(R=r(g[n]["R"], 7), W=r(g[n]["W"]), swivel=round(g[n]["swivel"], 4), shift=r(np.array(g[n]["S"]) - S0), pivot=r(TOOL[n]["pivot"])) for n in ("shift", "brake")}, legs=dict(right=leg(1), left=leg(-1)))


class Points:
    """What body_fit.py wants to know about the finished glove."""
    def __init__(s, j, d): s.j, s.d = j, d; s.ob = {o["name"]: (i, o) for i, o in enumerate(j["objects"])}; s.at = np.full(len(d["P"]), -1); s.at[d["M_i"]] = np.arange(len(d["M_i"]))
    def film(s, ids, a): from body_rig import D; R0, t0 = D.hand_local(a); return (s.d["M"][s.j["angles"].index(a)][s.at[ids]].astype(float) - t0) @ R0
    def ids(s, *names): return np.concatenate([np.arange(s.ob[n][1]["vfirst"], s.ob[n][1]["vfirst"] + s.ob[n][1]["vcount"]) for n in names])


HANG = -10                                                                                       # steering angle whose sleeve fits the arm at the levers (HANGING in body.ts)
def rig():
    import body_rig as R, body_fit as F; D = R.D; j, d = R.load(); ch, s = R.weights(j, d); pt = Points(j, d); log("chains"); Mi = d["M_i"]; k, q = ch[Mi], s[Mi]; right = pt.ids("GLOVE_R", "GLOVE_R.in"); g = np.isin(Mi, np.concatenate([right, pt.ids("GLOVE_L", "GLOVE_L.in")])); C = D.hp.WHEEL_C; rest = np.empty((len(j["angles"]), len(Mi), 3), "f4")
    for i, a in enumerate(j["angles"]): p = d["M"][i].astype(float); p[g] = (p[g] - C) @ D.wheel_rot(a).T + C; rest[i] = R.unplace(p, k, q, R.film(a))
    log("shapes in the rest pose"); z = np.load(R.OUT + "/glove_sim.npz"); gr = json.load(open(R.OUT + "/grips.json")); extra = np.empty((3, len(right), 3), "f4"); cuff = np.flatnonzero((k == 1) & ~g & (q > 5)); sleeve = rest[j["angles"].index(HANG)][cuff].astype(float)
    for m, n in enumerate(("open", "shift", "brake")):
        h = gr["shift" if n == "open" else n]; a = R.arm(np.array(h["R"]), np.array(h["W"]), np.array(h["S"]), h["swivel"]); X = F.full(pt, z[n], z)
        if n == "open": a = dict(a, f=a["Rh"] @ R.nrm(np.array([.06, 1, -.16]))); a["E"] = a["W"] - a["f"] * D.L_FORE       # simulated with the forearm like this
        B = {1: R.arm_chain(a)}; p = X @ a["Rh"].T + a["W"]; p, wide = over(p, R.place(sleeve, k[cuff], q[cuff], B), a["E"], a["f"]); log(n, "gauntlet widened by up to %.1f mm, mean %.1f" % (wide.max() * 1e3, wide[wide > 0].mean() * 1e3 if (wide > 0).any() else 0)); extra[m] = R.unplace(p, ch[right], s[right], B)
    t, uv = palm(j, d, pt); np.savez(I.OUT + "/body.npz", code=R.code(ch, s), rest=rest, extra=extra, right=right, palm=t, palm_uv=uv); json.dump(meta(), open(I.OUT + "/body.json", "w")); log("body.npz: palm", len(t), "triangles")


def over(p, sleeve, E, f, gap=.0012, most=.009):
    """The gauntlet has to lie over the cuff of the suit all around: pushed outwards, away from the bone, where the cuff would come through."""
    from scipy.ndimage import gaussian_filter, maximum_filter
    u = np.cross(f, (0, 0, 1.0)); u /= np.linalg.norm(u); v = np.cross(f, u); nt, na, lo, st = 48, 36, .10, .004
    def polar(x): r = x - E; t = r @ f; r = r - t[:, None] * f; l = np.linalg.norm(r, axis=1); return t, np.arctan2(r @ v, r @ u), l, r / np.maximum(l, 1e-9)[:, None]
    ts, as_, ls, _ = polar(sleeve); t, a, l, out = polar(p); ix = lambda t, a: (np.floor((t - lo) / st).astype(int), np.floor((a / (2 * np.pi) + .5) * na).astype(int) % na); S = np.zeros((nt, na)); G = np.full((nt, na), 9.0); i, m = ix(ts, as_); ok = (i >= 0) & (i < nt); np.maximum.at(S, (i[ok], m[ok]), ls[ok]); i, m = ix(t, a); ok = (i >= 0) & (i < nt); np.minimum.at(G, (i[ok], m[ok]), l[ok])
    need = np.clip(np.where((S > 0) & (G < 9), S + gap - G, 0), 0, most); need = gaussian_filter(maximum_filter(need, (3, 3), mode=("nearest", "wrap")), (1.0, .8), mode=("nearest", "wrap")); w = np.zeros(len(p)); w[ok] = need[i[ok], m[ok]]
    ti, ai = np.clip((t - lo) / st - .5, 0, nt - 1.001), (a / (2 * np.pi) + .5) * na - .5; i0, m0 = ti.astype(int), np.floor(ai).astype(int); x, y = ti - i0, ai - m0; N = lambda i, m: need[i, m % na]; w = np.where(ok, (N(i0, m0) * (1 - y) + N(i0, m0 + 1) * y) * (1 - x) + (N(i0 + 1, m0) * (1 - y) + N(i0 + 1, m0 + 1) * y) * x, 0); return p + out * w[:, None], w


def palm(j, d, pt):
    """The film never sees the palm of the right glove, so it has no place in the atlas. It gets the leather of a smooth piece of the same glove, at half the size."""
    from scipy.ndimage import distance_transform_edt
    z = np.load(f"{I.OUT}/atlas_driver.npz"); i, o = pt.ob["GLOVE_R"]; a = o["vfirst"]; leather = (d["OBJ"] == i) & (d["T"] < a + 45890).all(1); F = np.flatnonzero(leather & (z["chart"] < 0)); T = d["T"][F]
    P = d["P"]; e = np.max([np.linalg.norm(P[T[:, m]] - P[T[:, n]], axis=1) for m, n in ((0, 1), (1, 2), (2, 0))], 0); F, T = F[e < .02], T[e < .02]                 # a few triangles of the straps run right across the hand
    n = 1024; own = np.flatnonzero(leather & (z["chart"] >= 0)); id_, _ = I.raster(z["uv"][own].astype("f4") * n, n); far = distance_transform_edt(id_ > 0); y, x = np.unravel_index(far.argmax(), far.shape); r = far.max() / n * .68; log("palm: smooth leather around %.3f %.3f, radius %.0f texels of the atlas" % ((x + .5) / n, (y + .5) / n, r * 4096))
    A = d["A_rest"][:, :2] / 1e-3; c = A[T].reshape(-1, 2); mid = (c.min(0) + c.max(0)) / 2; half = np.linalg.norm(c - mid, axis=1).max(); uv = (A - mid) / half * r + np.array([(x + .5) / n, (y + .5) / n])
    import subprocess, os; u, inv = np.unique(T, return_inverse=True); dr = f"{I.OUT}/red_palm"; os.makedirs(dr, exist_ok=True); P[u].astype("f4").tofile(dr + "/v.f32"); uv[u].astype("f4").tofile(dr + "/a.f32"); np.full(len(u), 1, "f4").tofile(dr + "/t.f32"); inv.astype("u4").tofile(dr + "/i.u32"); json.dump(dict(attrs=2, weights=[1e-3] * 2, levels=[1.0], groups=[dict(first=0, count=len(T) * 3, name="palm")]), open(dr + "/job.json", "w"))
    subprocess.run(["node", os.path.join(I.HERE, "in_reduce.mjs"), dr, ".0004"], check=True, capture_output=True); T = u[np.fromfile(dr + "/o.u32", "u4").reshape(-1, 3)]; return T.astype("u4"), uv[T].astype("f4")


def poses():
    """The driver on his way: (steering, sleeve, shares of the three grips, bones). Hands on the wheel, the right one open between wheel and levers, on the lever, on the handbrake; the trunk leans."""
    from body_rig import D, S0, TOOL, OUT, PELVIS, NECK, arm, arm_chain, mirror, about, turn, mat, rot, np as _; gr = json.load(open(OUT + "/grips.json"))
    def tool(n, lean): g = gr[n]; c = TOOL[n]["pivot"]; T = rot((1, 0, 0), np.degrees(lean)); return T @ np.array(g["R"]), T @ (np.array(g["W"]) - c) + c, g["swivel"], np.array(g["S"])
    def rim(a): R, W = D.hand_pose(a); return R, W, D.spline(D._A, D.K_SWIVEL, a), S0 + D.shoulder_shift(a)
    def body(steer, hold, chest):
        C = about(turn(np.radians(chest)), PELVIS); Cm = mirror(C); R, W, sw, s = hold; q = arm(R, W, (C @ np.r_[s, 1])[:3], sw); l = rim(-steer); l = arm(l[0], l[1], (Cm @ np.r_[l[3], 1])[:3], l[2]); n = (C @ np.r_[NECK, 1])[:3]; return {1: arm_chain(q, C), 2: mirror(arm_chain(l, Cm)), 5: np.stack([np.eye(4), C, mat(np.eye(3), n - NECK)])}
    out = [(a, a, (0, 0, 0), body(a, rim(a), c)) for a in (-90, -45, -15, 0, 15, 45, 90) for c in ((-4, 4, 0), (3, -4, 0))]
    for a in (-20, 0, 25):
        r = rim(a)
        for x in (.1, .3, .5, .7, .9):
            for n, y in (("shift", 0), ("brake", 0)): e = tool(n, y); Q = turn_between(r[0], e[0], x); out.append((a, a + (HANG - a) * x, (1, 0, 0), body(a, (Q, r[1] * (1 - x) + e[1] * x + np.array((.012, -.02, .03)) * 4 * x * (1 - x), r[2] * (1 - x) + e[2] * x, r[3] * (1 - x) + e[3] * x), (-1 * x, 2 * x, 2 * x))))
        out += [(a, HANG, (0, 1, 0), body(a, tool("shift", y), (-1, 2.4, 2))) for y in (-.131, 0, .131)] + [(a, HANG, (0, 0, 1), body(a, tool("brake", y), (1, 2, -3))) for y in (0, .2, .35)]
    return out
def turn_between(A, B, x):
    from scipy.spatial.transform import Rotation as R; q = R.from_matrix(B @ A.T).as_rotvec(); return R.from_rotvec(q * x).as_matrix() @ A


PATCHED = ("GLOVE_R", "GLOVE_L", "SUIT_JACKET", "GLOVE_R.in", "GLOVE_L.in", "SUIT_JACKET.in", "HARNESS_SHOULDER", "NECK_BALACLAVA", "NECK_BALACLAVA.in")
def patch(rays=300000):
    """Rays from the seat (and, for the right glove, through the windows): where the original shows a surface and the reduced mesh something more than 4 mm behind it, and nothing next to it either, the triangle of the original comes back, with its neighbours."""
    import in_pack as K, body_rig as R, subprocess, os; from in_see import EYE
    d, q, F, T, N, uv, ch, need, fl = K.corners("driver"); names = np.array([o["name"] for o in q["objects"]]); r = np.load(f"{I.OUT}/red_driver.npz"); b = np.load(f"{I.OUT}/body.npz"); P0 = d["P"].astype("f8"); far = np.max([np.linalg.norm(P0[T[:, m]] - P0[T[:, n]], axis=1) for m, n in ((0, 1), (1, 2), (2, 0))], 0); ob = d["OBJ"][F]; stray = np.char.startswith(names[ob], "GLOVE") & (far > .02)
    T0 = np.concatenate([T[~stray], b["palm"]]).astype("i8"); id0 = np.concatenate([np.flatnonzero(~stray), np.full(len(b["palm"]), -1)]); T1 = np.concatenate([r["src"][r["tri"][r["kind"] != "glass"]], b["palm"]]).astype("i8"); k, s = (b["code"] >> 13).astype(int), (b["code"] & 8191) / 1024; mv = d["M_i"]; t = np.clip((s[mv] - 1) / 2, 0, 1); share = np.where(k[mv] == 1, t * t * (3 - 2 * t), 0); on = np.flatnonzero(k > 0); hit = np.zeros(len(T), "i8"); rng = np.random.default_rng(7); seen = lost = 0; j = np.arange(len(mv))
    def first(P, T, o, d_):
        B = I.Bvh(P, T); g = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); h_ = np.full(len(d_), -1); far_ = np.full(len(d_), 99.0); a = np.arange(len(d_)); t0 = np.zeros(len(d_))
        for _ in range(8):
            t, w, tr, _u = I.closest([B], o[a] + d_[a] * t0[a, None], d_[a], 1e-5, 30); ok = w >= 0; a, t, tr = a[ok], t[ok], tr[ok]; f = (g[tr] * d_[a]).sum(1) < 0; h_[a[f]] = tr[f]; far_[a[f]] = t0[a[f]] + t[f]; t0[a] += t + 1e-5; a = a[~f]
            if not len(a): break
        return h_, far_
    for steer, sleeve, grip, B in poses():
        x = np.clip((steer + (sleeve - steer) * share + 110) / 10, 0, 21.999); i = x.astype(int); f = (x - i)[:, None]; P = P0.copy(); P[mv] = b["rest"][i, j] * (1 - f) + b["rest"][i + 1, j] * f; P[b["right"]] = P[b["right"]] * (1 - sum(grip)) + sum(b["extra"][e] * w for e, w in enumerate(grip)); P[on] = R.place(P[on], k[on], s[on], B); hand = P[b["right"]].mean(0)
        for o, n in ((EYE + rng.uniform(-1, 1, (rays, 3)) * .08, rays), (None, rays // 2)):
            seat = o is not None
            if not seat: a = rng.uniform(-np.pi, np.pi, n); o = np.stack([-.2 + 2.6 * np.sin(a), 2.6 * np.cos(a), rng.uniform(.9, 2.2, n)], 1)
            aim = np.where(rng.random((n, 1)) < .6, hand + rng.normal(size=(n, 3)) * .11, np.array((-.33, -.15, .80)) + rng.normal(size=(n, 3)) * .22); d_ = aim - o; d_ /= np.linalg.norm(d_, axis=1, keepdims=True); h0, a0 = first(P, T0, o, d_); h1, a1 = first(P, T1, o, d_); m = np.flatnonzero((h0 >= 0) & (a1 > a0 + .004)); x = T0[h0[m]]; g = np.cross(P[x[:, 1]] - P[x[:, 0]], P[x[:, 2]] - P[x[:, 0]]); g /= np.maximum(np.linalg.norm(g, axis=1, keepdims=True), 1e-20); X = o[m] + d_[m] * a0[m, None]
            _, c = first(P, T1, X + g * .003, -g); m = m[c > .006]; tr = id0[h0[m]]; tr = tr[tr >= 0]; np.add.at(hit, tr if seat else tr[np.isin(names[ob[tr]], ("GLOVE_R", "GLOVE_R.in"))], 1);                                   # a surface that is there, only a little lower at the edge of the outline, is no hole
            seen += int((h0 >= 0).sum()); lost += len(m)
    want = (hit > 1) & np.isin(names[ob], PATCHED); log("holes: %.2f %% of what the rays meet," % (100 * lost / seen), "triangles", {n: int(want[names[ob] == n].sum()) for n in PATCHED}); W = I.weld(P0)
    for _ in range(1): p = np.zeros(int(W.max()) + 1, bool); p[W[T[want]].ravel()] = True; want |= p[W[T]].any(1) & np.isin(names[ob], PATCHED) & ~stray
    # one point per place in the atlas, then fewer triangles
    G = np.flatnonzero(want); key = np.concatenate([T[G].reshape(-1, 1), np.round(uv[G].reshape(-1, 2) * 262144).astype("i8")], 1); _, first_, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.reshape(-1, 3); src = T[G].ravel()[first_]; U = uv[G].reshape(-1, 2)[first_]; nn = N[G].reshape(-1, 3)[first_] / 32767.0; o = np.argsort(ob[G], kind="stable"); inv = inv[o]; oo = ob[G][o]; st = np.flatnonzero(np.r_[True, oo[1:] != oo[:-1]]); en = np.r_[st[1:], len(oo)]
    dr = f"{I.OUT}/red_patch"; os.makedirs(dr, exist_ok=True); P0[src].astype("f4").tofile(dr + "/v.f32"); np.concatenate([nn, U * 4096 / 4000], 1).astype("f4").tofile(dr + "/a.f32"); np.full(len(src), 1, "f4").tofile(dr + "/t.f32"); inv.astype("u4").tofile(dr + "/i.u32"); json.dump(dict(attrs=5, weights=[6e-4] * 3 + [.35] * 2, levels=[1.0], groups=[dict(first=int(a) * 3, count=int(e - a) * 3, name=str(names[oo[a]])) for a, e in zip(st, en)]), open(dr + "/job.json", "w"))
    subprocess.run(["node", os.path.join(I.HERE, "in_reduce.mjs"), dr, ".0005"], check=True, capture_output=True); t = np.fromfile(dr + "/o.u32", "u4").reshape(-1, 3); g = json.load(open(dr + "/o.json"))["groups"]; ob_ = np.empty(len(t), "i4")
    for (a, n), x in zip(g, st): ob_[a // 3:(a + n) // 3] = oo[x]
    u, t = np.unique(t, return_inverse=True); np.savez(f"{I.OUT}/patch.npz", tri=t.reshape(-1, 3).astype("u4"), obj=ob_, src=src[u], uv=U[u].astype("f4"), nrm=nn[u].astype("f4")); log("patch.npz:", int(want.sum()), "->", len(ob_), "triangles,", len(u), "points")


if __name__ == "__main__":
    what = I.args().get("what", "grips,glove,rig,patch").split(",")
    if "grips" in what: import body_grips; body_grips.main()
    if "glove" in what: import body_glove; body_glove.main()
    if "rig" in what: rig()
    if "patch" in what: patch()
