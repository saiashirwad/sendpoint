// The landing page's film: one reading session in a Claude Code window,
// annotated with Sendpoint as the app does it. A cursor selects lines of
// Claude's plan; spoken notes record into the voice tab under the line (its
// bars follow the real recording's loudness), transcribe, and show as a
// note; typed notes open under the line and are typed out. Kept notes become
// ticks on the screen edge, unfurl into slips, and ⌃⌘V pastes them back as
// Markdown. Everything runs on a clock that only advances while the window
// is on screen, so the film (and its audio) pauses when you scroll away.

import { notes, outro, plan, reply, type Line, type Note, type SpokenNote } from "../data/session";
import voices from "../data/voices.json";

type Clip = { src: string; duration: number; env: number[] };
type Vec = [number, number];
type Kept = { quote: string; body: string };

const clips = voices as Record<string, Clip>;
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const byId = (id: string) => document.getElementById(id)!;
const esc = (t: string) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;");
const el = (tag: string, cls: string, html = "") => {
  const e = document.createElement(tag);
  e.className = cls;
  e.innerHTML = html;
  return e;
};

const film = document.querySelector<HTMLElement>(".film")!;
const screen = byId("screen");
const scroll = byId("scroll");
const marks = byId("marks");
const after = byId("after");
const input = byId("input");
const keys = byId("keys");
const soundButton = byId("sound");
const unmuteButton = byId("unmute");
const unmuteBars = [...unmuteButton.querySelectorAll<HTMLElement>(".ubars i")];
const caret = '<span class="caret"></span>';

// ── a clock that runs only while the film is on screen ──────────────────────

let clock = 0;
let running = false;
let last = performance.now();
const waiters = new Set<{ at: number; done: () => void }>();
const tickers = new Set<(t: number) => void>();

const frame = (now: number) => {
  const dt = Math.min(now - last, 100);
  last = now;
  if (running) {
    clock += dt;
    for (const w of [...waiters]) if (clock >= w.at) (waiters.delete(w), w.done());
    for (const f of [...tickers]) f(clock);
  }
  requestAnimationFrame(frame);
};
requestAnimationFrame(frame);

const sleep = (ms: number) => new Promise<void>((done) => waiters.add({ at: clock + ms, done }));
const smooth = (p: number) => (p < 0.5 ? 2 * p * p : 1 - (-2 * p + 2) ** 2 / 2);
const tween = (ms: number, fn: (p: number) => void, ease = smooth) =>
  new Promise<void>((done) => {
    const start = clock;
    const f = (t: number) => {
      const p = Math.min(1, (t - start) / ms);
      fn(ease(p));
      if (p >= 1) (tickers.delete(f), done());
    };
    fn(0);
    tickers.add(f);
  });

// ── sound ───────────────────────────────────────────────────────────────────

const audio = Object.fromEntries(
  Object.entries(clips).map(([id, c]) => {
    const a = new Audio(c.src);
    a.preload = "auto";
    return [id, a];
  }),
);
// Sound is on by default, but browsers only allow it after the visitor's
// first click, tap or key press on the page; until then it is `unlocked: false`.
let sound = true;
let unlocked = false;
let speaking: { audio: HTMLAudioElement; start: number } | null = null;

// Keyboard and mouse: recorded keystrokes and clicks (public/sfx/CREDITS.txt),
// played through Web Audio so they land on the frame, each a touch varied.
const CREAMS = Array.from({ length: 6 }, (_, i) => `/sfx/cream-${i + 1}.wav`);
const SFX = { key: CREAMS, heavy: CREAMS, down: ["/sfx/mouse-down.wav"], up: ["/sfx/mouse-up.wav"] } as const;
type Sfx = keyof typeof SFX;
let ctx: AudioContext | null = null;
const buffers = new Map<string, AudioBuffer>();
const loadSfx = () => {
  if (ctx) return;
  ctx = new AudioContext();
  for (const src of new Set(Object.values(SFX).flat()))
    fetch(src)
      .then((r) => r.arrayBuffer())
      .then((b) => ctx!.decodeAudioData(b))
      .then((buf) => buffers.set(src, buf))
      .catch(() => {});
};
const GAIN: Record<Sfx, number> = { key: 0.34, heavy: 0.42, down: 0.5, up: 0.42 };
/** Space, Return and ⌘ are the same strokes pitched down: a deeper bottom-out. */
const RATE: Record<Sfx, number> = { key: 1, heavy: 0.86, down: 1, up: 1 };
/** Plays a click; returns how far behind the screen it will be heard, in ms. */
const click = (kind: Sfx): number => {
  if (!sound || !unlocked || !running || ctx?.state !== "running") return 0;
  const options = SFX[kind];
  const buf = buffers.get(options[Math.floor(Math.random() * options.length)]!);
  if (!buf) return 0;
  const source = ctx.createBufferSource();
  const gain = ctx.createGain();
  source.buffer = buf;
  source.playbackRate.value = RATE[kind] * (0.96 + Math.random() * 0.08);
  gain.gain.value = GAIN[kind] * (0.85 + Math.random() * 0.3);
  source.connect(gain).connect(ctx.destination);
  source.start();
  // Bluetooth output can trail the screen by 200 ms; the visual waits for it.
  return ((ctx.baseLatency || 0) + (ctx.outputLatency || 0)) * 1000;
};
/** A click whose visual lands when it is heard. */
const audible = (kind: Sfx) => sleep(click(kind));

const syncAudio = () => {
  if (!speaking) return;
  const a = speaking.audio;
  if (sound && unlocked && running) {
    a.currentTime = Math.max(0, (clock - speaking.start) / 1000);
    void a.play().catch(() => {});
  } else a.pause();
};
/** Until sound may play, one big Unmute over the window; then a speaker in the title bar. */
const showSound = () => {
  unmuteButton.classList.toggle("gone", unlocked);
  soundButton.classList.toggle("on", unlocked);
  soundButton.setAttribute("aria-pressed", String(sound));
  soundButton.setAttribute("aria-label", sound ? "Mute" : "Unmute");
};
/** The first click, tap or key press anywhere lets the page make sound. */
const unlock = () => {
  if (unlocked) return;
  unlocked = true;
  void ctx?.resume();
  for (const t of ["pointerdown", "keydown", "touchend"]) removeEventListener(t, unlock, true);
  showSound();
  syncAudio();
};
for (const t of ["pointerdown", "keydown", "touchend"]) addEventListener(t, unlock, true);
unmuteButton.addEventListener("click", () => {
  sound = true;
  unlock();
  showSound();
  syncAudio();
});
soundButton.addEventListener("click", () => {
  sound = !sound;
  showSound();
  syncAudio();
});
loadSfx();
showSound();

let onScreen = false;
const setRunning = () => {
  const next = onScreen && !document.hidden;
  if (next === running) return;
  running = next;
  last = performance.now();
  syncAudio();
};
new IntersectionObserver(([e]) => ((onScreen = !!e?.isIntersecting), setRunning()), { threshold: 0.3 }).observe(film);
document.addEventListener("visibilitychange", setRunning);

// ── the cursor ──────────────────────────────────────────────────────────────

const cursor = el(
  "div",
  "cursor",
  '<svg viewBox="0 0 14 21"><path d="M1 1v16.5l4-3.7 2.8 6.2 2.5-1.1-2.7-6h5.2z" fill="#000" stroke="#fff" stroke-width="1.1" stroke-linejoin="round"/></svg>',
);
document.body.append(cursor);
let cursorAt: Vec = [0, 0];
let follow: (() => Vec) | null = null;
tickers.add(() => {
  if (follow) cursorAt = follow();
  cursor.style.transform = `translate(${cursorAt[0]}px, ${cursorAt[1]}px)`;
});
const moveTo = async (to: () => Vec, ms: number) => {
  const from = cursorAt;
  follow = null;
  await tween(ms, (p) => {
    const t = to();
    cursorAt = [from[0] + (t[0] - from[0]) * p, from[1] + (t[1] - from[1]) * p];
  });
  follow = to;
};
const rest = (): Vec => {
  const r = screen.getBoundingClientRect();
  return [r.left + r.width * 0.72, r.top + r.height * 0.78];
};

// ── every keystroke, cast as KeyCastr shows them ────────────────────────────

const MODIFIERS = "⌃⌥⇧⌘";
let castLine: HTMLElement | null = null;
let castAt = 0; // clock time of the line's last keystroke
let castHeld = false; // a held shortcut keeps its line up
/** Shows a keystroke. A shortcut with modifiers is its own group; letters, space
 * and ↩ run on in one line until a pause. Each line floats up and fades once
 * the keys stop. */
const cast = (glyph: string) => {
  const shortcut = [...glyph].some((c) => MODIFIERS.includes(c));
  if (!castLine || shortcut || castLine.dataset.shortcut || clock - castAt > 1100) {
    castLine?.classList.add("out");
    const old = castLine;
    setTimeout(() => old?.remove(), 300);
    castLine = el("div", "cast");
    if (shortcut) castLine.dataset.shortcut = "1";
    keys.append(castLine);
  }
  castLine.append(glyph === " " ? el("span", "sp", "␣") : document.createTextNode(glyph));
  // a long run keeps only its newest keystrokes, as the caption scrolls
  while (castLine.scrollWidth > keys.clientWidth - 8 && castLine.firstChild) castLine.firstChild.remove();
  castAt = clock;
};
tickers.add((t) => {
  if (castLine && !castHeld && t - castAt > 1600) {
    castLine.classList.add("out");
    const old = castLine;
    setTimeout(() => old.remove(), 300);
    castLine = null;
  }
});
/** Each key of a shortcut goes down a beat after the last, as fingers do. */
const strike = async (ks: ReadonlyArray<string>, onFirst: () => void) => {
  for (const [i, k] of ks.entries()) {
    await audible(k === "↩" || k === "⌘" ? "heavy" : "key");
    if (i === 0) onFirst();
    await sleep(45);
  }
};
const press = async (ks: ReadonlyArray<string>, hold = 220) => {
  await strike(ks, () => cast(ks.join("")));
  await sleep(hold);
};

// ── lines of the reply, and what hangs under them ───────────────────────────

const lineEl = (line: Line) => document.querySelector<HTMLElement>(`.line[data-line="${line}"]`)!;
const quoteOf = (line: Line) => (line === "outro" ? outro : plan[line]!);
const rectsOf = (e: HTMLElement) => [...e.getClientRects()].filter((r) => r.width > 1);
/** A viewport rect in the coordinates of the scrolling transcript. */
const local = (r: DOMRect) => {
  const s = marks.getBoundingClientRect();
  return { left: r.left - s.left, top: r.top - s.top, right: r.right - s.left, bottom: r.bottom - s.top };
};

/** Drag a selection across a line, the cursor on its growing edge. */
const select = async (line: Line) => {
  const target = lineEl(line);
  await moveTo(() => {
    const r = rectsOf(target)[0]!;
    return [r.left - 2, r.top + r.height * 0.35];
  }, 650);
  await sleep(40);
  await audible("down");
  const hls: HTMLElement[] = [];
  for (const r of rectsOf(target).map(local)) {
    const hl = el("div", "hl");
    Object.assign(hl.style, { left: `${r.left}px`, top: `${r.top}px`, height: `${r.bottom - r.top}px`, width: "0px" });
    marks.append(hl);
    hls.push(hl);
    follow = () => {
      const b = hl.getBoundingClientRect();
      return [b.right, b.top + b.height * 0.35];
    };
    const w = r.right - r.left;
    await tween(Math.min(900, 200 + w * 1.4), (p) => (hl.style.width = `${w * p}px`), (p) => p);
  }
  click("up");
  return hls;
};

/** Where things hang under a passage, as the app places them. */
const under = (line: Line) => {
  const rs = rectsOf(lineEl(line)).map(local);
  const left = Math.min(...rs.map((r) => r.left));
  const right = Math.max(...rs.map((r) => r.right));
  return { left, right, bottom: rs[rs.length - 1]!.bottom, lastLeft: rs[rs.length - 1]!.left };
};

const openNote = (line: Line, text: string, hint: string) => {
  const u = under(line);
  const room = marks.clientWidth;
  // ui/view_note.mbt `note_width`: the passage plus the 14 pt text inset on both sides, 260 to 480 wide.
  const width = Math.min(Math.max(u.right - u.left + 28, 260), 480, room);
  const note = el("div", "ceramic note", `<div class="text">${esc(text)}</div><span class="hint">${hint}</span>`);
  Object.assign(note.style, {
    left: `${Math.max(0, Math.min(u.left - 14, room - width))}px`,
    top: `${u.bottom + 3}px`,
    width: `${width}px`,
  });
  marks.append(note);
  return note;
};

const BARS = 12;
const speak = async (n: SpokenNote) => {
  const clip = clips[n.id]!;
  const u = under(n.line);
  await strike(["⌘", "E"], () => {
    cast("⌘E");
    castHeld = true;
  });
  const tab = el("div", "smoke vtab", `<span class="live"></span><span class="bars">${"<i></i>".repeat(BARS)}</span><span class="label">0:00</span>`);
  Object.assign(tab.style, { left: `${u.lastLeft}px`, top: `${u.bottom + 4}px` });
  marks.append(tab);
  const bars = [...tab.querySelectorAll<HTMLElement>(".bars i")];
  const label = tab.querySelector<HTMLElement>(".label")!;

  const start = clock;
  speaking = { audio: audio[n.id]!, start };
  syncAudio();
  // a scrolling meter of the recording's loudness, newest on the right
  const level = (s: number) => {
    const v = clip.env[Math.round(s * 30)] ?? 0;
    return v < 0.08 ? 0 : Math.min(1, v ** 0.8);
  };
  const meter = (t: number) => {
    const s = (t - start) / 1000;
    label.textContent = `0:${String(Math.floor(s)).padStart(2, "0")}`;
    bars.forEach((b, i) => (b.style.height = `${3 + 11 * level(s - (BARS - 1 - i) * 0.09)}px`));
    // while muted, the Unmute button shows there is a voice to hear
    if (!unlocked) unmuteBars.forEach((b, i) => (b.style.height = `${4 + 14 * level(s - (4 - i) * 0.08)}px`));
  };
  tickers.add(meter);
  await sleep(clip.duration * 1000 + 200);
  tickers.delete(meter);
  unmuteBars.forEach((b) => (b.style.height = ""));
  speaking.audio.pause();
  speaking = null;
  castHeld = false;
  castAt = clock;

  // the microphone has closed: the sphere goes and the glass clears
  tab.querySelector(".live")?.remove();
  tab.classList.replace("smoke", "clear");
  label.textContent = "transcribing";
  const shimmer = (t: number) => {
    const crest = -2 + (BARS + 3) * (((t - start) / 900) % 1);
    bars.forEach((b, i) => {
      b.style.height = "3px";
      b.style.opacity = String(0.35 + 0.65 * Math.max(0, 1 - Math.abs(i - crest) / 2.5));
    });
  };
  tickers.add(shimmer);
  await sleep(1000);
  tickers.delete(shimmer);
  tab.classList.add("out");
  setTimeout(() => tab.remove(), 200);

  const note = openNote(n.line, n.text, "␣ edit");
  await sleep(1900);
  return note;
};

const type = async (n: Note) => {
  await press(["⌃", "⌘", "N"]);
  const note = openNote(n.line, "", "↩");
  const text = note.querySelector<HTMLElement>(".text")!;
  text.classList.add("typing");
  await sleep(350);
  for (const ch of n.text) {
    // each letter appears, in the note and the caption, when its keystroke is
    // heard (setTimeout keeps the order)
    setTimeout(() => {
      text.textContent += ch;
      cast(ch);
    }, click(ch === " " ? "heavy" : "key"));
    await sleep(ch === " " ? 70 + Math.random() * 70 : /[.,]/.test(ch) ? 160 : 34 + Math.random() * 46);
  }
  await sleep(500);
  text.classList.remove("typing");
  await press(["↩"], 260);
  return note;
};

// ── the edge tally, slips, and the paste ────────────────────────────────────

const edge = el("div", "edge");
const tally = el("div", "tally");
const undoChip = el("div", "smoke undo", "⌘Z Undo");
const slips = el("div", "slips");
tally.dataset.n = "0";
edge.append(slips, undoChip, tally);
edge.setAttribute("aria-hidden", "true");
document.body.append(edge);

let kept: Kept[] = [];
/** core/tally.mbt `tick_width`: longer notes draw longer ticks, 6 to 15 pt. */
const tickWidth = (body: string) => 6 + Math.min(body.length / 6, 9);
const renderEdge = (popLast = false) => {
  tally.dataset.n = String(kept.length);
  tally.innerHTML = kept
    .map((k, i) => `<i class="${popLast && i === kept.length - 1 ? "pop" : ""}" style="width:${tickWidth(k.body)}px"></i>`)
    .join("");
  slips.innerHTML = kept
    .map((k) => `<div class="ceramic slip"><div class="quote">${esc(k.quote)}</div><div class="body">${esc(k.body)}</div></div>`)
    .join("");
};

const keep = (line: Line, note: HTMLElement, hls: HTMLElement[]) => {
  const body = note.querySelector(".text")!.textContent!.trim();
  note.classList.add("out");
  setTimeout(() => note.remove(), 220);
  hls.forEach((h) => ((h.style.transition = "opacity .2s"), (h.style.opacity = "0"), setTimeout(() => h.remove(), 220)));
  kept.push({ quote: quoteOf(line), body });
  renderEdge(true);
};

/** core/markdown.mbt `compose`: each quote as a blockquote, then the note, split by `---`. */
const compose = (ks: ReadonlyArray<Kept>) =>
  ks.map((k) => `> ${k.quote}\n\n${k.body}`).join("\n\n---\n\n");
const markdownHTML = (md: string) =>
  md
    .split("\n")
    .map((l) => (l.startsWith(">") || l === "---" ? `<span class="q">${esc(l)}</span>` : esc(l)))
    .join("\n");

let offset = 0;
const scrollTo = (to: number, ms: number) => {
  const from = offset;
  return tween(ms, (p) => {
    offset = from + (to - from) * p;
    scroll.style.transform = `translateY(${-offset}px)`;
  });
};
const bottom = () => Math.max(0, scroll.offsetHeight - screen.clientHeight + 8);

const review = async () => {
  await moveTo(() => {
    const r = tally.getBoundingClientRect();
    return [r.left + 9, r.top + r.height / 2 - 4];
  }, 1000);
  tally.classList.add("lit");
  slips.classList.add("on");
  await sleep(700);
  await moveTo(() => {
    const r = slips.getBoundingClientRect();
    return [r.left + r.width * 0.55, r.top + r.height * 0.42];
  }, 700);
  await sleep(3000);
  await moveTo(rest, 900);
  slips.classList.remove("on");
  tally.classList.remove("lit");
};

const pasteAndSend = async () => {
  await press(["⌃", "⌘", "V"], 300);
  const md = compose(kept);
  input.innerHTML = `❯ ${markdownHTML(md)}${caret}`;
  input.scrollTop = input.scrollHeight;
  tally.classList.add("hollow");
  undoChip.classList.add("on");
  await sleep(2300);
  await press(["↩"], 260);

  input.innerHTML = `❯ ${caret}`;
  after.innerHTML = `<div class="row you"><span class="d">❯ </span>${markdownHTML(md)}</div><div class="row"> </div>`;
  const spin = el("div", "row", "");
  after.append(spin);
  kept = [];
  tally.classList.remove("hollow");
  undoChip.classList.remove("on");
  renderEdge();
  await scrollTo(bottom(), 2600);

  const frames = "·✢✳✶✻✽";
  const spinning = (t: number) => {
    spin.innerHTML = `<span class="spin">${frames[Math.floor(t / 110) % frames.length]} Pondering…</span> <span class="d">(esc to interrupt)</span>`;
  };
  tickers.add(spinning);
  await sleep(1500);
  tickers.delete(spinning);

  spin.innerHTML = `<i class="bullet"></i>${esc(reply.lead)}`;
  const rows = [" ", ...reply.plan.map((p, i) => `${i + 1}. ${p}`), " ", reply.next];
  for (const r of rows) {
    after.append(el("div", r.trim() ? "row ind" : "row", esc(r)));
    void scrollTo(bottom(), 220);
    await sleep(r.trim() ? 170 : 60);
  }
  await sleep(5500);
};

const reset = async () => {
  await tween(500, (p) => (after.style.opacity = String(1 - p)));
  after.innerHTML = "";
  after.style.opacity = "";
  marks.querySelectorAll(".hl, .note, .vtab").forEach((e) => e.remove());
  await scrollTo(0, 800);
};

// ── the film ────────────────────────────────────────────────────────────────

const play = async () => {
  cursorAt = rest();
  follow = rest;
  cursor.classList.add("on");
  for (;;) {
    await sleep(1100);
    for (const n of notes) {
      const hls = await select(n.line);
      await sleep(250);
      const note = n.kind === "voice" ? await speak(n) : await type(n);
      keep(n.line, note, hls);
      await moveTo(rest, 700);
      await sleep(500);
    }
    await review();
    await sleep(400);
    await pasteAndSend();
    await reset();
  }
};

if (reduced) {
  // no film, so nothing to hear
  unmuteButton.classList.add("gone");
  // No film: the session as it ends, notes on the edge and pasted in the prompt.
  kept = notes.map((n) => ({ quote: quoteOf(n.line), body: n.text }));
  renderEdge();
  input.innerHTML = `❯ ${markdownHTML(compose(kept))}${caret}`;
} else {
  void play();
}
