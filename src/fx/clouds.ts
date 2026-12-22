/** Clouds that a blow leaves in the air: dust, in the rain more spray than dust, and the steam of a leaking radiator. Which parcels of mist there are follows from the damage and its clock alone, so a replay shows the same ones whichever way it runs.
 * This part makes a short list for every picture, cloud.wgsl does the rest. Runs without a graphics card. */
import type { Burst, DamageNow, DamageState } from '../damage/types.ts';
import { surfacePoint, type Track } from '../world/track.ts';

/** Numbers of a cloud as in cloud.wgsl; clouds of one picture. */
export const CLOUD = 20, CLOUDS = 24;
/** Seconds after which no dust is left, blows that raise some, numbers of such a blow, metres from the camera. */
const LIFE = 3.3, MOST = 500, BLOW = 16, FAR = 90;
/** Steam: seconds between two parcels and how long the oldest ones live. */
const EVERY = 1 / 40, PLUME = 2.6;
const clamp = (x: number, a: number, b: number) => x < a ? a : x > b ? b : x, mix = (a: number, b: number, k: number) => a + (b - a) * k;
type Three = readonly [number, number, number];
/** Colours of the dust: gravel beside the road, what little lies on asphalt, earth, what comes off a stone or a tree. */
const GRAVEL: Three = [1, .94, .82], GREY: Three = [.95, .93, .89], EARTH: Three = [.80, .69, .54], STONE: Three = [1, .98, .93], WOOD: Three = [.90, .80, .64];

export class Clouds {
  readonly f = new Float32Array(CLOUDS * CLOUD); private u = new Uint32Array(this.f.buffer); /** clouds and parcels of this picture */ length = 0; parcels = 0;
  private time = new Float64Array(MOST); private blows = new Float32Array(MOST * BLOW); private count = 0; private done = 0; private last: Burst | null = null; private track: Track; private at = { s: 0, d: 0 }; private hint = NaN; private ground = surfacePoint();

  constructor(track: Track) { this.track = track; }

  private follow(state: DamageState) {
    const b = state.bursts; if (b.length < this.done || (this.done && b[this.done - 1] !== this.last)) { this.done = this.count = 0; this.last = null; }
    while (this.done < b.length) { const q = this.last = b[this.done++]; if (q.kind === 'touch' && q.force > 1.2) this.blow(q); }
  }
  /** Two clouds: one bursts out between car and obstacle, the other one is shaken out from under the car and lies over the ground. There is little to stir up on asphalt, and what there is comes as spray when it is wet. */
  private blow(b: Burst) {
    const T = this.track; T.project(b.x, b.y, this.hint, this.at); this.hint = this.at.s; const { soft, dirt } = T.surface(this.at.s, this.at.d, this.ground), bare = 1 - clamp(soft * 1.6 + dirt * .8, 0, 1), hard = b.force - 1, of = b.made === 'stone' ? STONE : b.made === 'wood' ? WOOD : EARTH, high = clamp(b.z - b.floor, .05, 1.2);
    const put = (x: number, y: number, z: number, high: number, push: number, away: number, spread: number, wide: number, area: number, tint: Three) => {
      const k = this.count; if (k >= MOST) return; const o = k * BLOW; this.blows.set([x, y, z, high, b.vx * push + b.nx * away, b.vy * push + b.ny * away, 0, spread, tint[0], tint[1], tint[2], area, wide, b.seed, 9 + 2.2 * Math.min(hard, 13), bare], o); this.time[k] = b.t; this.count++;
    };
    const land: Three = [0, 1, 2].map(k => mix(mix(GRAVEL[k], EARTH[k], soft), GREY[k], bare)) as unknown as Three; put(b.x, b.y, b.z, high, .16, .5 + .10 * b.force, 1.1 + .26 * b.force, .16, .36 * hard, [0, 1, 2].map(k => mix(of[k], land[k], .5)) as unknown as Three);
    if (hard > 2) put(b.x + b.nx * .7, b.y + b.ny * .7, b.floor + .16, .12, .10, 0, .9 + .16 * b.force, .60, .23 * hard, land);
  }

  /** The list for this picture; inside = seen from the seat, where steam must not hide the road. */
  list(D: DamageNow, rain: number, camera: ArrayLike<number>, yawRate: number, speed: number, inside: boolean) {
    this.length = this.parcels = 0; const S = D.state, f = this.f, u = this.u; if (!S.bursts.length) return; this.follow(S); const wet = clamp(rain * 1.4, 0, 1), since = D.t - S.steam;
    if (since > 0) {
      // the same parcel keeps its number as long as it lives, so it stays itself from picture to picture
      const o = 0, n = Math.floor(since / EVERY), life = PLUME / (1 + speed / 11); f.set([since, yawRate, S.leak, since - n * EVERY, 0, 0, 0, life, 1, 1, 1, 2.1 * S.leak * EVERY * (1 + speed * .22) * (inside ? .7 : 1), inside ? 1 : 0, wet, EVERY], o); u[o + 15] = 7; u[o + 16] = 0; u[o + 17] = this.parcels = Math.min(n + 1, Math.ceil(life / EVERY)); u[o + 18] = n; u[o + 19] = 1; this.length = 1;
    }
    for (let k = this.count - 1; k >= 0 && this.length < CLOUDS; k--) {
      const age = D.t - this.time[k], q = k * BLOW, B = this.blows; if (age <= 0) continue; if (age > LIFE) break; if (Math.abs(B[q] - camera[12]) > FAR || Math.abs(B[q + 1] - camera[13]) > FAR) continue;
      const o = this.length++ * CLOUD, n = Math.round(B[q + 14]), dark = 1 - .18 * wet, bare = B[q + 15]; f[o] = B[q]; f[o + 1] = B[q + 1]; f[o + 2] = B[q + 2]; f[o + 3] = age; for (let j = 4; j < 8; j++) f[o + j] = B[q + j]; for (let j = 8; j < 11; j++) f[o + j] = B[q + j] * dark; f[o + 11] = B[q + 11] * (1 - bare * (.48 + .24 * wet)) / n; f[o + 12] = B[q + 3]; f[o + 13] = wet; f[o + 14] = B[q + 12];
      u[o + 15] = Math.floor(B[q + 13] * 4294967295) ^ Math.imul(k, 0x9E3779B1); u[o + 16] = this.parcels; u[o + 17] = n; u[o + 18] = Math.round(wet * (45 + 35 * bare)); u[o + 19] = 0; this.parcels += n;
    }
  }
}
