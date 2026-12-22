/** The sound of the game. Everything is synthesised live in the audio thread (synth.ts); this class loads the data, starts the audio thread and tells it once per picture what the car does.
 *
 *   const audio = new GameAudio(); await audio.load('assets/');            before the first click: the audio thread prepares itself
 *   button: audio.start();                                                 browsers allow sound only after a click or a key
 *   every picture: audio.update(car, events, weather, view, dt);           no call for a third of a second = silence
 *
 * A replay needs nothing more: the clock of the car (car.t) tells when it is held, when it winds (both silent) and when it runs in slow motion (everything gets slower and deeper together). */
import type { CarEvent, CarState, Weather } from '../types.ts';
import { loadPack, parsePack } from '../core/pack.ts';
import { BEEPS, Controls, type AudioView } from './controls.ts';
import { SR } from './dsp.ts';
import type { SoundArrays, SoundData, SoundMeta } from './kit.ts';
import type { ToWorklet } from './worklet.ts';
import workletUrl from './worklet.ts?worker&url';

export { Ears, type AudioView } from './controls.ts';
export type BeepKind = keyof typeof BEEPS;

/** Reads audio.pack into plain arrays. */
export async function loadSound(url: string, onProgress?: (part: number) => void, bytes?: Uint8Array): Promise<SoundData> {
  const p = bytes ? parsePack<SoundMeta>(bytes, url) : await loadPack<SoundMeta>(url, onProgress ? (n, all) => onProgress(all ? n / all : 0) : undefined), arrays: SoundArrays = {}; await Promise.all(Object.keys(p.entries).map(async k => { arrays[k] = { shape: p.shape(k), data: await p.get(k) as Float32Array }; })); return { meta: p.meta, arrays };
}
/** Adds the synthesiser to an audio context (also to an OfflineAudioContext). Resolves when it is ready to play. */
export async function addSynth(ctx: BaseAudioContext, data: SoundData): Promise<{ node: AudioWorkletNode; ready: Promise<void> }> {
  await ctx.audioWorklet.addModule(workletUrl); const node = new AudioWorkletNode(ctx, 'rally-synth', { numberOfInputs: 0, numberOfOutputs: 1, outputChannelCount: [2] }), ready = new Promise<void>((ok, bad) => { node.port.onmessage = e => { if (e.data.ready) ok(); else if (e.data.error) bad(new Error(e.data.error)); }; }); node.port.postMessage({ data } satisfies ToWorklet); return { node, ready };
}

export class GameAudio {
  /** null until load(); state of the browser's audio */ context: AudioContext | null = null;
  /** the synthesiser in it (to connect a meter) */ get output(): AudioNode | null { return this.node; }
  private data: SoundData | null = null; private node: AudioWorkletNode | null = null; private making: Promise<void> | null = null; private controls = new Controls(); private time = 0; private paused = false; private sleep = 0; private wanted = false; private held = false;

  /** base = folder of the assets ("assets/"). `bytes` = content of audio/audio.pack when somebody else has loaded it. */
  async load(base: string, onProgress?: (part: number) => void, bytes?: Uint8Array): Promise<void> {
    const d = this.data = await loadSound(base + 'audio/audio.pack', onProgress, bytes), C = this.controls; C.open = d.arrays.open.data as Float32Array; C.openStep = d.meta.openStep; C.patch = d.arrays.patch.data as Uint8Array;
    // an audio context may exist before the first click, it only has to wait; the synthesiser is built meanwhile (half a second in the audio thread)
    try { await this.make(); } catch { this.context = null; this.making = null; /* start() tries again */ }
  }
  private make() {
    return this.making ??= (async () => { const c = this.context = new AudioContext({ sampleRate: SR, latencyHint: 'interactive' }), { node, ready } = await addSynth(c, this.data!); this.node = node; ready.catch(e => console.warn('sound:', e.message)); node.connect(c.destination); if (this.paused) this.send({ pause: true }); })();
  }
  private send(m: ToWorklet) { this.node?.port.postMessage(m); }

  /** Call it from a click or a key. */
  async start(): Promise<void> { if (!this.data) return; this.wanted = true; const resume = this.context?.resume(); await this.make(); await (resume ?? this.context!.resume()); if (this.paused) this.setPaused(true); }

  /** Once per picture. dt = seconds since the last picture, on the clock of the game. */
  update(car: CarState, events: readonly CarEvent[], weather: Weather, view: AudioView, dt: number) {
    const C = this.controls; if (!this.wanted || this.paused || dt <= 0 || this.context?.state !== 'running') { C.reset(); C.events.length = 0; return; }
    C.update(car, events, weather, view, dt); this.time += Math.min(dt, .25) * C.rate;
    // a replay that is held or winds is silent: no engine that hums the same note for ever
    if (C.still !== this.held) { this.held = C.still; this.send({ pause: this.held }); } if (this.held) { C.events.length = 0; return; }
    this.send({ row: C.row.slice(), events: C.events.length ? Float32Array.from(C.events) : null, time: this.time }); C.events.length = 0;
  }

  /** 0 … 1 each. master .8 = loudness of the film; 0 = silent. */
  setVolumes(master: number, engine: number, effects: number) { this.controls.volumes = [master, engine, effects]; }
  /** Fades out in 30 ms and lets the audio thread sleep. */
  setPaused(paused: boolean) {
    this.paused = paused; clearTimeout(this.sleep); this.send({ pause: paused || this.held }); const c = this.context; if (!c || !this.wanted) return; if (paused) this.sleep = setTimeout(() => { if (this.paused) c.suspend().catch(() => {}); }, 250) as unknown as number; else c.resume().catch(() => {});
  }
  /** Signals of the time keeper. */
  beep(kind: BeepKind) { if (this.wanted) this.send({ beep: BEEPS[kind] }); }
  dispose() { clearTimeout(this.sleep); this.wanted = false; this.send({ end: true }); this.node?.disconnect(); this.context?.close().catch(() => {}); this.node = null; this.context = null; this.making = null; }
}
