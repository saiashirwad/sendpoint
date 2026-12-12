// One context, unlocked by the sound button, for speech and input sounds.
// Only a running frame may start a voice. A fetch finishing after pause, mute
// or a tab switch can populate the cache but can never start playback.
const keys = Array.from({ length: 6 }, (_, i) => `/sfx/cream-${i + 1}.wav`);
const effects = { key: keys, heavy: keys, down: ["/sfx/mouse-down.wav"], up: ["/sfx/mouse-up.wav"] };
export type Effect = keyof typeof effects;
const gain = { key: 0.34, heavy: 0.42, down: 0.5, up: 0.42 };
const rate = { key: 1, heavy: 0.86, down: 1, up: 1 };

export class Soundtrack {
  private context?: AudioContext;
  private buffers = new Map<string, AudioBuffer>();
  private loading = new Set<string>();
  private sources = new Set<AudioBufferSourceNode>();
  private voice?: { started: number; position: number };
  private waitingSince?: number;
  private enabled = false;

  constructor(private button: HTMLElement, clips: string[]) {
    button.addEventListener("click", () => {
      if (this.enabled) return this.mute();
      try {
        this.context ??= new AudioContext();
        this.enabled = true;
        this.label("Mute");
        this.resume();
        for (const src of [...clips, ...new Set(Object.values(effects).flat())]) void this.load(src);
      } catch {
        this.mute("Retry sound");
      }
    });
  }

  private label(title: string) {
    this.button.setAttribute("aria-pressed", String(this.enabled));
    this.button.title = title;
    this.button.querySelector("span")!.textContent = title;
  }

  private mute(title = "Unmute") {
    this.enabled = false;
    this.stop();
    this.label(title);
  }

  resume() {
    const ctx = this.context;
    if (this.enabled && ctx && ctx.state !== "running") {
      void ctx.resume().catch(() => {
        if (this.enabled && ctx.state !== "running") this.mute("Retry sound");
      });
    }
  }

  stop() {
    for (const source of this.sources) source.stop();
    this.sources.clear();
    this.voice = undefined;
    this.waitingSince = undefined;
  }

  private async load(src: string) {
    if (this.buffers.has(src) || this.loading.has(src)) return;
    this.loading.add(src);
    try {
      const response = await fetch(src, { signal: AbortSignal.timeout(8000) });
      if (!response.ok) throw new Error(String(response.status));
      this.buffers.set(src, await this.context!.decodeAudioData(await response.arrayBuffer()));
    } catch (error) {
      console.warn("Could not load demo audio", src, error);
    } finally {
      this.loading.delete(src);
    }
  }

  private source(buffer: AudioBuffer) {
    const source = this.context!.createBufferSource();
    source.buffer = buffer;
    this.sources.add(source);
    source.onended = () => this.sources.delete(source);
    return source;
  }

  // While speaking, sample the audio clock directly. Slow rendering should
  // skip meter frames, never stretch the clip or shift the next selection.
  position(src: string, clock: number, start: number, delta: number) {
    const ctx = this.context;
    if (!this.enabled || !ctx) return clock + delta;
    const buffer = this.buffers.get(src);
    if (!buffer || ctx.state !== "running") {
      this.waitingSince ??= performance.now();
      if ((!buffer && !this.loading.has(src)) || performance.now() - this.waitingSince > 3000) {
        this.mute("Retry sound");
        return clock + delta;
      }
      return clock;
    }
    this.waitingSince = undefined;
    if (!this.voice) {
      const offset = (clock - start) / 1000;
      if (offset >= buffer.duration) return clock + delta;
      const source = this.source(buffer);
      source.connect(ctx.destination);
      const started = ctx.currentTime;
      source.start(started, offset);
      this.voice = { started, position: clock };
    }
    return this.voice.position + (ctx.currentTime - this.voice.started) * 1000;
  }

  click(kind: Effect) {
    const ctx = this.context;
    if (!this.enabled || ctx?.state !== "running") return 0;
    const options = effects[kind].filter((src) => this.buffers.has(src));
    if (!options.length) return 0;
    const src = options[Math.floor(Math.random() * options.length)]!;
    const source = this.source(this.buffers.get(src)!);
    const volume = ctx.createGain();
    source.playbackRate.value = rate[kind] * (0.96 + Math.random() * 0.08);
    volume.gain.value = gain[kind] * (0.85 + Math.random() * 0.3);
    source.connect(volume).connect(ctx.destination);
    source.start();
    return ((ctx.baseLatency || 0) + (ctx.outputLatency || 0)) * 1000;
  }
}
