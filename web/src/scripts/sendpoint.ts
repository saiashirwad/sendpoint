// Sendpoint, running on its own landing page. Select a line in any
// [data-annotate] block and a note opens under it (ui/view_note.mbt); ⌘E
// records into the voice tab instead (core/underline.mbt), tap to latch or
// hold to talk; kept notes become ticks on the screen edge (core/tally.mbt)
// that unfurl into slips; ⌃⌘V pastes them as the app does (core/markdown.mbt)
// into the prompt, and ⌘Z undoes the paste.

type Note = { quote: string; body: string; range: Range };

const finePointer = matchMedia("(hover: hover) and (pointer: fine)").matches;
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const wait = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));

const el = <K extends keyof HTMLElementTagNameMap>(tag: K, cls: string, html = "") => {
  const e = document.createElement(tag);
  e.className = cls;
  e.innerHTML = html;
  return e;
};
const esc = (t: string) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;");

/** core/markdown.mbt `compose`: each quote as a blockquote, then the note, notes split by `---`. */
const compose = (notes: ReadonlyArray<Note>) =>
  notes
    .map((n) =>
      [n.quote && n.quote.split("\n").map((l) => (l ? `> ${l}` : ">")).join("\n"), n.body].filter(Boolean).join("\n\n"),
    )
    .join("\n\n---\n\n");

/** core/tally.mbt `tick_width`: longer notes draw longer ticks, 6 to 15 pt. */
const tickWidth = (body: string) => 6 + Math.min(body.length / 6, 9);

const markdownHTML = (md: string) =>
  md
    .split("\n")
    .map((l) => (l.startsWith(">") || l === "---" ? `<span class="q">${esc(l)}</span>` : esc(l)))
    .join("\n");

// ── layers ──────────────────────────────────────────────────────────────────

const layer = el("div", "layer"); // page coordinates: notes, highlights, voice tab
const edge = el("div", "edge"); // the screen's right edge: tally, slips, undo
const tally = el("button", "glass tally");
const undoChip = el("button", "glass undo", "⌘Z");
const slips = el("div", "slips");
tally.type = undoChip.type = "button";
tally.dataset.n = "0";
undoChip.setAttribute("aria-label", "Undo the paste");
edge.append(slips, undoChip, tally);
document.body.append(layer, edge);

const input = document.getElementById("input")!;
const reply = document.getElementById("reply")!;
const promptBox = document.getElementById("prompt")!;
const caret = '<span class="caret"></span>';

// ── kept notes and the tally ────────────────────────────────────────────────

let notes: Note[] = [];
let pasted: { notes: Note[]; timer: number } | null = null;

const render = (popLast = false) => {
  const shown = pasted?.notes ?? notes;
  tally.dataset.n = String(shown.length);
  tally.classList.toggle("hollow", pasted !== null);
  tally.setAttribute("aria-label", `${shown.length} note${shown.length === 1 ? "" : "s"}. Show them`);
  tally.innerHTML = shown
    .map((n, i) => `<i class="${popLast && i === shown.length - 1 ? "pop" : ""}" style="width:${tickWidth(n.body)}px"></i>`)
    .join("");
  slips.innerHTML =
    notes
      .map(
        (n, i) =>
          `<div class="glass slip" data-i="${i}"><div class="quote">${esc(n.quote)}</div><div class="body">${esc(n.body)}</div></div>`,
      )
      .join("") + (notes.length ? '<button type="button" class="clear">Clear</button>' : "");
};

const keep = (n: Note) => {
  notes.push(n);
  render(true);
};

let closing = 0;
const openSlips = (on: boolean) => {
  clearTimeout(closing);
  if (on && notes.length && !pasted) slips.classList.add("on");
  else if (!on) closing = window.setTimeout(() => slips.classList.remove("on"), 220);
};
if (finePointer) {
  for (const t of [tally, slips]) {
    t.addEventListener("mouseenter", () => openSlips(true));
    t.addEventListener("mouseleave", () => openSlips(false));
  }
}
tally.addEventListener("click", () => {
  if (slips.classList.contains("on") && !finePointer) slips.classList.remove("on");
  else openSlips(true);
});

/** Light the passage a note answers, as clicking a slip does. */
const flash = (range: Range) => {
  const block = range.startContainer.parentElement?.closest("p, h1") ?? range.startContainer.parentElement;
  block?.scrollIntoView({ behavior: reduced ? "auto" : "smooth", block: "center" });
  setTimeout(() => {
    const marks = highlight(range);
    setTimeout(() => marks.forEach((m) => m.remove()), 1400);
  }, reduced ? 0 : 380);
};
slips.addEventListener("click", (e) => {
  const target = e.target as HTMLElement;
  if (target.closest(".clear")) {
    notes = [];
    render();
    slips.classList.remove("on");
    return;
  }
  const slip = target.closest<HTMLElement>(".slip");
  if (slip) flash(notes[Number(slip.dataset.i)]!.range);
});

// ── highlights and the note under a passage ─────────────────────────────────

const highlight = (range: Range) =>
  [...range.getClientRects()]
    .filter((r) => r.width > 1)
    .map((r) => {
      const h = el("div", "hl");
      Object.assign(h.style, {
        left: `${r.left + scrollX}px`,
        top: `${r.top + scrollY}px`,
        width: `${r.width}px`,
        height: `${r.height}px`,
      });
      layer.append(h);
      return h;
    });

type Draft = {
  note: HTMLElement;
  text: HTMLElement;
  hint: HTMLElement;
  marks: HTMLElement[];
  range: Range;
  quote: string;
  say: string;
  line: DOMRect; // the passage's last line, in page coordinates
  voice: Voice | null;
  preview: number;
};
let draft: Draft | null = null;
let latched = false;

const dismiss = () => {
  if (!draft) return;
  const d = draft;
  draft = null;
  latched = false;
  clearTimeout(d.preview);
  d.voice?.cancel();
  d.marks.forEach((m) => m.remove());
  d.note.classList.add("out");
  setTimeout(() => d.note.remove(), 200);
};

const commit = () => {
  if (!draft) return;
  const body = draft.text.textContent?.trim() ?? "";
  if (body) keep({ quote: draft.quote, body, range: draft.range });
  dismiss();
};

const openNote = (range: Range) => {
  dismiss();
  const rects = [...range.getClientRects()].filter((r) => r.width > 1);
  const quote = range.toString().replace(/\s+/g, " ").trim();
  if (!rects.length || quote.length < 2) return;
  const block = (range.startContainer.parentElement ?? document.body).closest<HTMLElement>("[data-say]");
  const marks = highlight(range);
  getSelection()?.removeAllRanges();

  const left = Math.min(...rects.map((r) => r.left));
  const right = Math.max(...rects.map((r) => r.right));
  const last = rects[rects.length - 1]!;
  // ui/view_note.mbt `note_width`: the passage plus the text inset, 260 to 480 wide.
  const width = Math.min(Math.max(right - left + 24, 260), 480, innerWidth - 56);
  const x = Math.max(8, Math.min(left - 12, innerWidth - width - 44));

  const note = el("div", "glass note");
  const text = el("div", "text");
  const hint = el("span", "hint", "↩");
  text.contentEditable = "true";
  text.spellcheck = false;
  text.dataset.ph = finePointer ? "Type a note, or hold ⌘E to talk" : "Type a note";
  note.append(text, hint);
  Object.assign(note.style, { left: `${x + scrollX}px`, top: `${last.bottom + scrollY + 3}px`, width: `${width}px` });
  layer.append(note);
  text.focus();

  draft = {
    note,
    text,
    hint,
    marks,
    range: range.cloneRange(),
    quote,
    say: block?.dataset.say ?? "Worth a closer look.",
    line: new DOMRect(last.left + scrollX, last.top + scrollY, last.width, last.height),
    voice: null,
    preview: 0,
  };

  text.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      commit();
    }
  });
};

for (const root of document.querySelectorAll<HTMLElement>("[data-annotate]")) {
  const check = () =>
    setTimeout(() => {
      const sel = getSelection();
      if (!sel || sel.isCollapsed || !sel.rangeCount) return;
      const range = sel.getRangeAt(0);
      if (root.contains(range.commonAncestorContainer)) openNote(range);
    }, 0);
  root.addEventListener("mouseup", check);
  root.addEventListener("touchend", check);
  root.addEventListener("keyup", (e) => e.shiftKey && check());
}
document.addEventListener("mousedown", (e) => {
  const t = e.target as HTMLElement;
  if (draft && !t.closest(".note, .edge")) dismiss();
});
addEventListener("resize", dismiss);

// ── voice: the tab under the passage, then the transcript in the note ───────

type Voice = { stop: () => void; cancel: () => void; started: number };

const BARS = 12;
const startVoice = (d: Draft): Voice => {
  d.note.style.visibility = "hidden";
  const tab = el("div", "glass vtab", `<span class="live"></span><span class="bars">${"<i></i>".repeat(BARS)}</span><span class="label">0:00</span>`);
  Object.assign(tab.style, { left: `${d.line.left}px`, top: `${d.line.bottom + 4}px` });
  layer.append(tab);
  const bars = [...tab.querySelectorAll<HTMLElement>(".bars i")];
  const label = tab.querySelector<HTMLElement>(".label")!;
  const levels = Array<number>(BARS).fill(0);
  const started = performance.now();
  let timer = window.setInterval(() => {
    // a scrolling meter: newest level on the right (core/underline.mbt)
    levels.shift();
    const t = performance.now() / 1000;
    levels.push(Math.max(0, 0.45 + 0.4 * Math.sin(t * 5.3) * Math.sin(t * 1.7) + (Math.random() - 0.5) * 0.5));
    bars.forEach((b, i) => (b.style.height = `${3 + 11 * Math.min(1, levels[i]!)}px`));
    label.textContent = `0:${String(Math.floor((performance.now() - started) / 1000)).padStart(2, "0")}`;
  }, 90);

  let done = false;
  const cancel = () => {
    done = true;
    clearInterval(timer);
    tab.remove();
  };
  const stop = () => {
    if (done) return;
    done = true;
    clearInterval(timer);
    tab.querySelector(".live")?.remove();
    label.textContent = "transcribing";
    let phase = 0;
    timer = window.setInterval(() => {
      phase += 0.065;
      const crest = -2 + (BARS + 3) * (phase % 1);
      bars.forEach((b, i) => {
        b.style.height = "3px";
        b.style.opacity = String(0.35 + 0.65 * Math.max(0, 1 - Math.abs(i - crest) / 2.5));
      });
    }, 60);
    setTimeout(() => {
      clearInterval(timer);
      tab.remove();
      if (draft !== d) return;
      // the read-only transcript: ␣ to edit it, otherwise it keeps itself
      d.voice = null;
      d.note.style.visibility = "";
      d.text.contentEditable = "false";
      d.text.textContent = d.say;
      d.hint.textContent = "␣ edit";
      d.preview = window.setTimeout(commit, 1700);
    }, 900);
  };
  return { stop, cancel, started };
};

const editTranscript = (d: Draft) => {
  clearTimeout(d.preview);
  d.text.contentEditable = "true";
  d.hint.textContent = "↩";
  d.text.focus();
  getSelection()?.selectAllChildren(d.text);
  getSelection()?.collapseToEnd();
};

// ── paste into the prompt, and ⌘Z ───────────────────────────────────────────

const PROMPT = `❯ ${caret}`;
let replying = 0;

const answer = (sent: ReadonlyArray<Note>) => {
  const n = sent.length;
  const head = `Got your ${n} note${n === 1 ? "" : "s"}, each under the line it answers.`;
  const onTheReply = sent.some((s) => s.range.startContainer.parentElement?.closest(".transcript"));
  return onTheReply
    ? `${head} Readers never lock the file, right. But WAL is still one writer at a time: a second writer waits or gets SQLITE_BUSY. And a hung reader doesn't break writes; it only keeps the WAL from shrinking.`
    : `${head} Get Sendpoint to do this in any app on your Mac.`;
};

const paste = () => {
  if (draft?.text.isContentEditable && draft.text.textContent?.trim()) commit();
  if (!notes.length || pasted) return;
  const md = compose(notes);
  input.innerHTML = `❯ ${markdownHTML(md)}${caret}`;
  promptBox.scrollIntoView({ behavior: reduced ? "auto" : "smooth", block: "nearest" });
  slips.classList.remove("on");
  const sent = notes;
  notes = [];
  pasted = {
    notes: sent,
    timer: window.setTimeout(() => send(sent, md), 1700),
  };
  render();
  undoChip.classList.add("on");
};

const undo = () => {
  if (!pasted) return;
  clearTimeout(pasted.timer);
  notes = pasted.notes.concat(notes);
  pasted = null;
  input.innerHTML = PROMPT;
  undoChip.classList.remove("on");
  render();
};

const send = async (sent: ReadonlyArray<Note>, md: string) => {
  const run = ++replying;
  pasted = null;
  undoChip.classList.remove("on");
  render();
  input.innerHTML = PROMPT;
  reply.innerHTML = `<span class="you">❯ ${markdownHTML(md)}</span>`;
  const line = el("span", "");
  reply.append(line);
  const frames = "·✢✳✶✻✽";
  for (let k = 0; k < 14 && run === replying; k++) {
    line.innerHTML = `<span class="spin">${frames[k % frames.length]} Pondering…</span>`;
    await wait(105);
  }
  if (run !== replying) return;
  line.innerHTML = '<span class="dot"></span>';
  for (const word of answer(sent).split(" ")) {
    if (run !== replying) return;
    line.append(`${word} `);
    await wait(reduced ? 0 : 28);
  }
};

promptBox.addEventListener("click", paste);
promptBox.addEventListener("keydown", (e) => {
  if (e.key !== "Enter" && e.key !== " ") return;
  e.preventDefault();
  paste();
});
undoChip.addEventListener("click", undo);

// ── keys ────────────────────────────────────────────────────────────────────

document.addEventListener("keydown", (e) => {
  const key = e.key.toLowerCase();
  if (e.metaKey && e.ctrlKey && key === "v") {
    e.preventDefault();
    paste();
  } else if (e.metaKey && key === "z" && pasted) {
    e.preventDefault();
    undo();
  } else if (e.metaKey && key === "e" && draft) {
    e.preventDefault();
    if (e.repeat) return;
    if (draft.voice && latched) {
      latched = false;
      draft.voice.stop();
    } else if (!draft.voice && !draft.text.textContent?.trim()) {
      draft.voice = startVoice(draft);
    }
  } else if (e.key === "Escape") {
    dismiss();
  } else if (e.key === " " && draft?.preview && !draft.text.isContentEditable) {
    e.preventDefault();
    editTranscript(draft);
  }
});
document.addEventListener("keyup", (e) => {
  const v = draft?.voice;
  if (!v || latched || !(e.key === "Meta" || e.key.toLowerCase() === "e")) return;
  // core: tap ⌘E to latch, hold to talk
  if (performance.now() - v.started < 350) latched = true;
  else v.stop();
});

// ── the maker's notes are already kept when the page opens ──────────────────

const makerNotes = JSON.parse(document.getElementById("maker-notes")?.textContent ?? "[]") as Array<{
  target: string;
  body: string;
}>;
for (const { target, body } of makerNotes) {
  const mark = document.getElementById(target);
  if (!mark) continue;
  const range = document.createRange();
  range.selectNodeContents(mark);
  notes.push({ quote: mark.textContent?.trim() ?? "", body, range });
}
render();
if (!reduced) {
  tally.classList.add("beckon");
  // unfurl once so the edge reads as something to hover, then fold back
  setTimeout(() => {
    if (draft || slips.matches(":hover")) return;
    openSlips(true);
    setTimeout(() => !slips.matches(":hover") && !tally.matches(":hover") && openSlips(false), 2600);
  }, 1400);
}
