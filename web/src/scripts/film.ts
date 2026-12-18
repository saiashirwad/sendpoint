// The Talk preview follows the default Second tap = Paste setting.
// One continuous voice tab follows each new selection in a session.
// Clicking the tab saves without pasting, tapping right Option again
// pastes the entire queue into the focused prompt.
import { notes, outro, plan, reply, session, type Line, type TypedNote, type SpokenNote } from "../data/session";
import { Soundtrack, type Effect } from "./soundtrack";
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

const screen = byId("screen");
const scroll = byId("scroll");
const marks = byId("marks");
const after = byId("after");
const input = byId("input");
const keys = byId("keys");
const soundButton = byId("sound");
const pauseButton = byId("pause");
const caret = '<span class="caret"></span>';

// ── a clock that runs only while the film is on screen ──────────────────────

const sound = new Soundtrack(soundButton, Object.values(clips).map((clip) => clip.src));
let speaking: { src: string; start: number } | null = null;
let clock = 0;
let running = false;
let last = performance.now();
const waiters = new Set<{ at: number; done: () => void }>();
const tickers = new Set<(t: number) => void>();

const frame = (now: number) => {
  const delta = Math.max(0, Math.min(now - last, 100));
  last = now;
  clock = speaking ? sound.position(speaking.src, clock, speaking.start, delta) : clock + delta;
  for (const w of [...waiters]) if (clock >= w.at) (waiters.delete(w), w.done());
  for (const f of [...tickers]) f(clock);
  drawCursor();
  frameId = requestAnimationFrame(frame);
};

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

const audible = (kind: Effect) => sleep(sound.click(kind));

// Manual pause survives scrolling, tab changes and back/forward cache restores.
let paused = false;
let onScreen = false;
let pageActive = true;
let frameId = 0;
const setRunning = () => {
  const next = onScreen && pageActive && !document.hidden && !paused;
  if (next === running) return;
  running = next;
  if (running) {
    sound.resume();
    last = performance.now();
    frameId = requestAnimationFrame(frame);
  } else {
    cancelAnimationFrame(frameId);
    sound.stop();
  }
};

const observePlayback = () => {
  pauseButton.addEventListener("click", () => {
    paused = !paused;
    pauseButton.title = paused ? "Play demo" : "Pause demo";
    pauseButton.setAttribute("aria-label", pauseButton.title);
    pauseButton.classList.toggle("paused", paused);
    setRunning();
  });
  new IntersectionObserver((entries) => {
    onScreen = !!entries.at(-1)?.isIntersecting;
    setRunning();
  }).observe(screen);
  document.addEventListener("visibilitychange", setRunning);
  window.addEventListener("pagehide", () => { pageActive = false; setRunning(); });
  window.addEventListener("pageshow", () => { pageActive = true; setRunning(); });
};

// ── the cursor ──────────────────────────────────────────────────────────────

const cursor = el(
  "div",
  "cursor",
  '<svg viewBox="0 0 14 21"><path d="M1 1v16.5l4-3.7 2.8 6.2 2.5-1.1-2.7-6h5.2z" fill="#000" stroke="#fff" stroke-width="1.1" stroke-linejoin="round"/></svg>',
);
document.body.append(cursor);
let cursorAt: Vec = [0, 0];
let follow: (() => Vec) | null = null;
const drawCursor = () => {
  if (follow) cursorAt = follow();
  cursor.style.transform = `translate(${cursorAt[0]}px, ${cursorAt[1]}px)`;
};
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

let castLine: HTMLElement | null = null;
let castAt = 0; // clock time of the line's last keystroke
/** Shows a keystroke. A shortcut with modifiers is its own group; letters, space
 * and ↩ run on in one line until a pause. Each line floats up and fades once
 * the keys stop. */
const cast = (glyph: string) => {
  const shortcut = glyph.length > 1;
  if (!castLine || shortcut || castLine.dataset.shortcut || clock - castAt > 1100) {
    castLine?.classList.add("out");
    const old = castLine;
    void sleep(300).then(() => old?.remove());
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
  if (castLine && t - castAt > 1600) {
    castLine.classList.add("out");
    const old = castLine;
    void sleep(300).then(() => old.remove());
    castLine = null;
  }
});
/** Each key of a shortcut goes down a beat after the last, as fingers do. */
const strike = async (ks: ReadonlyArray<string>, onFirst: () => void) => {
  for (const [i, k] of ks.entries()) {
    await audible(k === "↩" || k === "⌘" || k === "⌥" ? "heavy" : "key");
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
const rectsOf = (e: HTMLElement) => {
  const rows = [...e.getClientRects()].filter((r) => r.width > 1);
  return rows.length ? rows : [e.getBoundingClientRect()];
};
/** A viewport rect in the coordinates of the scrolling transcript. */
const local = (r: DOMRect) => {
  const s = marks.getBoundingClientRect();
  return { left: r.left - s.left, top: r.top - s.top, right: r.right - s.left, bottom: r.bottom - s.top };
};

const selectionOffset = (target: HTMLElement) => {
  // Leave room for a three-line note under the last selected row.
  const bounds = local(target.getBoundingClientRect());
  return Math.max(0, Math.min(offset, bounds.top - 12), bounds.bottom + 92 - screen.clientHeight);
};

/** Keep one drag fraction across line wraps, including a resize while paused. */
const select = async (line: Line, tab?: HTMLElement) => {
  const target = lineEl(line);
  const next = selectionOffset(target);
  if (next !== offset) await scrollTo(next, 350);
  await moveTo(() => {
    const r = rectsOf(target)[0]!;
    return [r.left - 2, r.top + r.height * 0.35];
  }, 650);
  await sleep(40);
  await audible("down");
  let progress = 0;
  let rows: { highlight: HTMLElement; width: number }[] = [];
  let total = 0;
  let tip = target;
  const draw = (fraction: number) => {
    progress = fraction;
    let remaining = total * progress;
    for (const { highlight, width } of rows) {
      if (remaining >= 0) tip = highlight;
      highlight.style.width = `${Math.max(0, Math.min(width, remaining))}px`;
      remaining -= width;
    }
  };
  const layout = () => {
    tip = target;
    rows.forEach(({ highlight }) => highlight.remove());
    rows = rectsOf(target).map(local).map((r) => {
      const highlight = el("div", "hl");
      Object.assign(highlight.style, { left: `${r.left}px`, top: `${r.top}px`, height: `${r.bottom - r.top}px` });
      marks.append(highlight);
      return { highlight, width: r.right - r.left };
    });
    total = rows.reduce((sum, r) => sum + r.width, 0);
    draw(progress);
  };
  layout();
  follow = () => {
    const b = tip.getBoundingClientRect();
    return [b.right, b.top + b.height * 0.35];
  };
  if (tab) position(tab, line);
  const observer = new ResizeObserver(() => {
    setOffset(selectionOffset(target));
    layout();
    drawCursor();
    marks.querySelectorAll<HTMLElement>(".note, .vtab").forEach((element) => position(element, line));
  });
  observer.observe(screen);
  await tween(Math.min(900, 200 + total * 1.4), draw, (p) => p);
  sound.click("up");
  return () => {
    observer.disconnect();
    for (const { highlight } of rows) {
      highlight.style.transition = "opacity .2s";
      highlight.style.opacity = "0";
      void sleep(220).then(() => highlight.remove());
    }
  };
};

/** Where things hang under a passage, as the app places them. */
const under = (line: Line) => {
  const rs = rectsOf(lineEl(line)).map(local);
  const left = Math.min(...rs.map((r) => r.left));
  const right = Math.max(...rs.map((r) => r.right));
  return { left, right, bottom: rs[rs.length - 1]!.bottom, lastLeft: rs[rs.length - 1]!.left };
};

const position = (element: HTMLElement, line: Line) => {
  const u = under(line);
  if (element.classList.contains("vtab")) {
    Object.assign(element.style, { left: `${u.lastLeft}px`, top: `${u.bottom + 4}px` });
    return;
  }
  const room = marks.clientWidth;
  // ui/view_note.mbt `note_width`: the passage plus the 14 pt text inset on both sides, 260 to 480 wide.
  const width = Math.min(Math.max(u.right - u.left + 28, 260), 480, room);
  Object.assign(element.style, {
    left: `${Math.max(0, Math.min(u.left - 14, room - width))}px`,
    top: `${u.bottom + 3}px`,
    width: `${width}px`,
  });
};

const openNote = (line: Line, text: string, hint: string) => {
  const note = el("div", "ceramic note", `<div class="text">${esc(text)}</div><span class="hint">${hint}</span>`);
  position(note, line);
  marks.append(note);
  return note;
};

const BARS = 12;
const tapTalk = (action: string) => strike(["⌥"], () => cast(`Tap right ⌥ · ${action}`));

const clickAt = async (element: HTMLElement) => {
  await moveTo(() => {
    const r = element.getBoundingClientRect();
    return [r.left + Math.min(60, r.width / 2), r.top + r.height / 2];
  }, 550);
  await audible("down");
  await sleep(90);
  sound.click("up");
};

const voiceMeter = (tab: HTMLElement) => {
  const bars = [...tab.querySelectorAll<HTMLElement>(".bars i")];
  const label = tab.querySelector<HTMLElement>(".label")!;

  const dot = tab.querySelector<HTMLElement>(".live")!;
  return (clip: Clip, s: number, elapsed: number) => {
    const level = (time: number) => {
      const v = clip.env[Math.round(time * 30)] ?? 0;
      return v < 0.08 ? 0 : Math.min(1, v ** 0.8);
    };
    const time = `${Math.floor(elapsed / 60)}:${String(elapsed % 60).padStart(2, "0")}`;
    if (label.textContent !== time) label.textContent = time;
    bars.forEach((b, i) => (b.style.height = `${3 + 11 * level(s - (bars.length - 1 - i) * 0.09)}px`));
    dot.style.opacity = [0, 0.07, 0.14, 0.21].some((age) => level(s - age)) ? "1" : "0.3";
  };
};

const talk = async (parts: readonly SpokenNote[], end: "keep" | "paste") => {
  let clearSelection = await select(parts[0]!.line);
  await sleep(250);
  await tapTalk("Start notes");
  const tab = el("div", "smoke vtab", `<span class="live"></span><span class="bars">${"<i></i>".repeat(BARS)}</span><span class="label">0:00</span>`);
  position(tab, parts[0]!.line);
  marks.append(tab);
  const bars = [...tab.querySelectorAll<HTMLElement>(".bars i")];
  const label = tab.querySelector<HTMLElement>(".label")!;

  const draw = voiceMeter(tab);
  const start = clock;
  let clipStart = start;
  let clip = clips[parts[0]!.id]!;
  const meter = (t: number) => draw(clip, (t - clipStart) / 1000, Math.floor((t - start) / 1000));
  tickers.add(meter);
  for (const [index, part] of parts.entries()) {
    if (index > 0) {
      clearSelection();
      clearSelection = await select(part.line, tab);
      // Closed parts finish decoding while the next passage is being spoken.
      const previous = parts[index - 1]!;
      void sleep(1500).then(() => keep(previous.line, previous.text));
      await sleep(250);
    }
    clip = clips[part.id]!;
    clipStart = clock;
    speaking = { src: clip.src, start: clipStart };
    await sleep(clip.duration * 1000 + 200);
    sound.stop();
    speaking = null;
  }

  if (end === "keep") {
    await clickAt(tab);
    cast("Click tab · Keep note");
  } else {
    await review();
    await clickAt(input);
    await tapTalk("Paste notes");
  }
  tickers.delete(meter);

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
  void sleep(200).then(() => tab.remove());

  const lastPart = parts[parts.length - 1]!;
  keep(lastPart.line, lastPart.text);
  if (end === "keep") {
    const preview = openNote(lastPart.line, lastPart.text, "␣ edit");
    await moveTo(rest, 500);
    await sleep(1400);
    dismiss(preview);
  }
  clearSelection();
  if (end === "paste") await pasteAndSend();
};

const type = async (n: TypedNote) => {
  const clearSelection = await select(n.line);
  await sleep(250);
  await press(["⌃", "⌘", "N"]);
  const note = openNote(n.line, "", "↩");
  const text = note.querySelector<HTMLElement>(".text")!;
  text.classList.add("typing");
  await sleep(350);
  let lastLetter: Promise<void> | undefined;
  for (const ch of n.text) {
    // Keep output latency on the same pausable clock as the key presses.
    lastLetter = audible(ch === " " ? "heavy" : "key").then(() => {
      text.textContent += ch;
      cast(ch);
    });
    await sleep(ch === " " ? 70 + Math.random() * 70 : /[.,]/.test(ch) ? 160 : 34 + Math.random() * 46);
  }
  await lastLetter;
  await sleep(500);
  text.classList.remove("typing");
  await press(["↩"], 260);
  clearSelection();
  dismiss(note);
  keep(n.line, n.text);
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
  const cards = kept
    .map((k) => `<div class="ceramic slip"><div class="quote">${esc(k.quote)}</div><div class="body">${esc(k.body)}</div></div>`)
    .join("");
  slips.innerHTML = cards ? `${cards}<div class="smoke clear-slips">Clear</div>` : "";
};

const dismiss = (note: HTMLElement) => {
  note.classList.add("out");
  void sleep(220).then(() => note.remove());
};

const keep = (line: Line, body: string) => {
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
const setOffset = (value: number) => {
  offset = value;
  scroll.style.transform = `translateY(${-offset}px)`;
};
const scrollTo = (to: number, ms: number) => {
  const from = offset;
  return tween(ms, (p) => setOffset(from + (to - from) * p));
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
  const headline = voiceMeter(document.querySelector<HTMLElement>(".headline-tab")!);
  const sample = clips["sync-interval"]!;
  for (;;) {
    const start = clock;
    const animate = (t: number) => {
      const seconds = (t - start) / 1000;
      headline(sample, seconds % sample.duration, Math.floor(seconds));
    };
    tickers.add(animate);
    await sleep(1100);
    for (const step of session) {
      if (step.kind === "talk") await talk(step.parts, step.end);
      else await type(step);
      await moveTo(rest, 700);
      await sleep(500);
    }
    await reset();
    tickers.delete(animate);
  }
};

if (reduced) {
  document.querySelector(".playback")?.remove();
  // No film: the session as it ends, notes on the edge and pasted in the prompt.
  kept = notes.map((n) => ({ quote: quoteOf(n.line), body: n.text }));
  renderEdge();
  input.innerHTML = `❯ ${markdownHTML(compose(kept))}${caret}`;
} else {
  observePlayback();
  void play();
}
