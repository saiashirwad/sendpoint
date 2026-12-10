// The top of the page. The headline writes itself as the voice tab listens:
// words land one by one with a row of level bars riding after them, timed
// on the loudness of the line spoken aloud (src/data/headline.json, made the
// same way as the film's voices; nothing plays), and the recording dot
// settles into the full stop. The page's links wait on the screen edge as
// notes: hover or tap the tab to unfurl them.

import headline from "../data/headline.json";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const finePointer = matchMedia("(hover: hover) and (pointer: fine)").matches;

// ── the headline ────────────────────────────────────────────────────────────

const h1 = document.getElementById("headline")!;
const words = [...h1.querySelectorAll<HTMLElement>(".w")];
const period = h1.querySelector<HTMLElement>(".period")!;

const write = () =>
  new Promise<void>((done) => {
    if (reduced) {
      words.forEach((w) => w.classList.add("on"));
      period.classList.add("on");
      return done();
    }
    const BARS = 12;
    const listener = document.createElement("span");
    listener.className = "listener";
    listener.setAttribute("aria-hidden", "true");
    listener.innerHTML = `<span class="live"></span><span class="bars">${"<i></i>".repeat(BARS)}</span>`;
    const bars = [...listener.querySelectorAll<HTMLElement>("i")];
    h1.append(listener);
    /** Rides just after `word` (or at the start of the first word), centred on its line. */
    const follow = (word: HTMLElement, after: boolean) => {
      const w = word.getBoundingClientRect();
      const h = h1.getBoundingClientRect();
      const em = parseFloat(getComputedStyle(h1).fontSize);
      const x = (after ? w.right + em * 0.18 : w.left) - h.left;
      const y = w.top - h.top + (w.height - em * 0.8) / 2;
      listener.style.transform = `translate(${x}px, ${y}px)`;
    };
    follow(words[0]!, false);

    // each word lands when the voice reaches it: onsets spread over the
    // voiced span in proportion to the words' lengths
    const env = headline.env;
    const voiced = env.flatMap((v, i) => (v > 0.12 ? [i / 30] : []));
    const from = voiced[0] ?? 0;
    const to = voiced[voiced.length - 1] ?? headline.duration;
    const lengths = words.map((w) => (w.textContent?.length ?? 0) + 1);
    const total = lengths.reduce((a, b) => a + b, 0);
    let acc = 0;
    const onsets = lengths.map((l) => {
      const at = from + ((to - from) * acc) / total;
      acc += l;
      return at;
    });
    const level = (s: number) => {
      const v = env[Math.round(s * 30)] ?? 0;
      return v < 0.08 ? 0 : Math.min(1, v ** 0.8);
    };

    const lead = 0.5; // a beat before the first word
    const start = performance.now();
    const frame = (now: number) => {
      const s = (now - start) / 1000 - lead;
      words.forEach((w, i) => {
        if (s >= onsets[i]! && !w.classList.contains("on")) {
          w.classList.add("on");
          follow(w, true);
        }
      });
      bars.forEach((b, i) => (b.style.height = `${0.1 + 0.7 * level(s - (BARS - 1 - i) * 0.07)}em`));
      if (s < headline.duration + 0.2) return void requestAnimationFrame(frame);
      // the bars fold away and the recording dot becomes the full stop
      words.forEach((w) => w.classList.add("on"));
      listener.style.opacity = "0";
      setTimeout(() => {
        listener.remove();
        period.classList.add("on");
        done();
      }, 220);
    };
    requestAnimationFrame(frame);
  });

// ── the links on the screen edge ────────────────────────────────────────────

const edge = document.getElementById("navedge")!;
const tab = document.getElementById("nav-tally")!;
const hero = document.getElementById("hero")!;

/** Level with the headline: the edge of the screen, scrolling with the page. */
const place = () => {
  const r = hero.getBoundingClientRect();
  edge.style.top = `${r.top + scrollY + r.height / 2}px`;
};
place();
addEventListener("resize", place);
void document.fonts?.ready.then(place);

let closing = 0;
const setOpen = (open: boolean) => {
  clearTimeout(closing);
  edge.classList.toggle("open", open);
  tab.setAttribute("aria-expanded", String(open));
};
const closeSoon = () => {
  clearTimeout(closing);
  closing = window.setTimeout(() => setOpen(false), 220);
};
const engaged = () => edge.matches(":hover") || edge.contains(document.activeElement);

if (finePointer) {
  edge.addEventListener("mouseenter", () => setOpen(true));
  edge.addEventListener("mouseleave", () => !edge.contains(document.activeElement) && closeSoon());
}
tab.addEventListener("click", () => setOpen(!edge.classList.contains("open")));
edge.addEventListener("focusin", () => setOpen(true));
edge.addEventListener("focusout", () => setTimeout(() => !engaged() && closeSoon(), 0));
document.addEventListener("keydown", (e) => e.key === "Escape" && setOpen(false));
document.addEventListener("click", (e) => !edge.contains(e.target as Node) && setOpen(false));

// Once the headline is written, unfurl the links once so the edge reads as
// something to open, then fold them back.
void write().then(async () => {
  if (reduced) return;
  await new Promise((r) => setTimeout(r, 500));
  if (engaged()) return;
  setOpen(true);
  await new Promise((r) => setTimeout(r, 2600));
  if (!engaged()) setOpen(false);
});
