// Records the spoken notes in src/data/session.ts with Gemini TTS, all in
// one voice, into public/voices/<id>.mp3, and writes
// src/data/voices.json with each clip's duration and loudness envelope (what
// drives the voice tab's level bars).
//
//   GEMINI_API_KEY=… bun scripts/voices.ts          # records missing clips
//   GEMINI_API_KEY=… bun scripts/voices.ts --force  # records every clip again
//
// A clip is recorded again when its words or the voice change.

import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { notes, type SpokenNote } from "../src/data/session";

// The 3.8 TTS models speak everything they are given, direction included,
// so they get only the words to say.
const MODELS = ["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts"];
const VOICE = "Kore";
const RATE = 24_000; // Gemini TTS returns 24 kHz mono 16-bit PCM
const FPS = 30; // envelope samples per second

const root = join(import.meta.dir, "..");
const outDir = join(root, "public/voices");
const dataFile = join(root, "src/data/voices.json");
const force = process.argv.includes("--force");
const key = process.env.GEMINI_API_KEY ?? process.env.GOOGLE_API_KEY;
if (!key) throw new Error("Set GEMINI_API_KEY (or GOOGLE_API_KEY).");

type Clip = { src: string; duration: number; env: number[]; hash: string };
const previous: Record<string, Clip> = existsSync(dataFile) ? JSON.parse(readFileSync(dataFile, "utf8")) : {};
mkdirSync(outDir, { recursive: true });

async function speak(n: SpokenNote): Promise<Buffer> {
  let lastError = "";
  for (const model of MODELS) {
    const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
      method: "POST",
      headers: { "content-type": "application/json", "x-goog-api-key": key! },
      body: JSON.stringify({
        contents: [{ parts: [{ text: n.said }] }],
        generationConfig: {
          responseModalities: ["AUDIO"],
          speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: VOICE } } },
        },
      }),
    });
    if (!res.ok) {
      lastError = `${model}: ${res.status} ${(await res.text()).slice(0, 200)}`;
      continue;
    }
    const body = (await res.json()) as {
      candidates?: Array<{ content?: { parts?: Array<{ inlineData?: { data?: string } }> } }>;
    };
    const data = body.candidates?.[0]?.content?.parts?.find((p) => p.inlineData?.data)?.inlineData?.data;
    if (data) return Buffer.from(data, "base64");
    lastError = `${model}: no audio in the response`;
  }
  throw new Error(`Could not record "${n.id}". ${lastError}`);
}

/** Runs ffmpeg with `input` on stdin and returns stdout. */
async function ffmpeg(args: string[], input: Buffer): Promise<Buffer> {
  const proc = Bun.spawn(["ffmpeg", "-hide_banner", "-loglevel", "error", ...args], {
    stdin: input,
    stdout: "pipe",
    stderr: "pipe",
  });
  const [out, err, code] = await Promise.all([
    new Response(proc.stdout).arrayBuffer(),
    new Response(proc.stderr).text(),
    proc.exited,
  ]);
  if (code !== 0) throw new Error(`ffmpeg failed: ${err}`);
  return Buffer.from(out);
}

// Trim leading and trailing silence, keeping a short breath at each end.
const TRIM =
  "silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.12,areverse,silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.2,areverse";
// After the tail burst is cut: trim the new tail and fade the last 60 ms, so
// the clip never ends on a click.
const END = "areverse,silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.2,afade=t=in:d=0.06,areverse";

/**
 * Gemini's 3.8 TTS ends a clip with ~170 ms of loud noise after the last word:
 * two short bursts (40 ms, then 30 ms of digital silence, then noise right up
 * to the last sample). Speech fades out; these stop at full level. So while
 * the clip ends on a short run that stops loud, drop that run.
 */
function dropTailBurst(pcm: Buffer): Buffer {
  const samples = new Int16Array(pcm.buffer, pcm.byteOffset, Math.floor(pcm.length / 2));
  const hop = RATE / 100; // 10 ms frames
  const rms: number[] = [];
  for (let i = 0; i + hop <= samples.length; i += hop) {
    let sum = 0;
    for (let j = i; j < i + hop; j++) sum += (samples[j]! / 32768) ** 2;
    rms.push(Math.sqrt(sum / hop));
  }
  const quiet = (i: number) => rms[i]! < 0.02;
  let end = rms.length;
  for (let pass = 0; pass < 3; pass++) {
    while (end > 0 && quiet(end - 1)) end--;
    if (end === 0 || rms[end - 1]! < 0.3) break;
    let start = end;
    while (start > 0 && !quiet(start - 1)) start--;
    if (end - start > 15) break; // a long loud run is speech, not the burst
    end = start;
  }
  return pcm.subarray(0, end * hop * 2);
}

const pcmIn = ["-f", "s16le", "-ar", String(RATE), "-ac", "1", "-i", "pipe:0"];

/** Loudness per 1/FPS second, 0 to 1, against the clip's own loud parts. */
function envelope(pcm: Buffer): number[] {
  const samples = new Int16Array(pcm.buffer, pcm.byteOffset, Math.floor(pcm.length / 2));
  const hop = RATE / FPS;
  const rms: number[] = [];
  for (let i = 0; i + hop <= samples.length; i += hop) {
    let sum = 0;
    for (let j = i; j < i + hop; j++) sum += (samples[j]! / 32768) ** 2;
    rms.push(Math.sqrt(sum / hop));
  }
  const loud = [...rms].sort((a, b) => a - b)[Math.floor(rms.length * 0.95)] || 1;
  return rms.map((v) => Math.round(Math.min(1, v / loud) * 100) / 100);
}

const spoken = notes.filter((n): n is SpokenNote => n.kind === "voice");
const clips: Record<string, Clip> = {};
for (const n of spoken) {
  const hash = createHash("sha256").update(JSON.stringify([n.said, VOICE])).digest("hex").slice(0, 12);
  const file = join(outDir, `${n.id}.mp3`);
  const old = previous[n.id];
  if (!force && old?.hash === hash && existsSync(file)) {
    clips[n.id] = old;
    continue;
  }
  process.stderr.write(`recording ${n.id}… `);
  const raw = await speak(n);
  const pcmOut = ["-f", "s16le", "-ar", String(RATE), "-ac", "1", "pipe:1"];
  const trimmed = dropTailBurst(await ffmpeg([...pcmIn, "-af", TRIM, ...pcmOut], raw));
  const pcm = await ffmpeg([...pcmIn, "-af", END, ...pcmOut], trimmed);
  writeFileSync(file, await ffmpeg([...pcmIn, "-c:a", "libmp3lame", "-b:a", "64k", "-f", "mp3", "pipe:1"], pcm));
  const duration = Math.round((pcm.length / 2 / RATE) * 100) / 100;
  clips[n.id] = { src: `/voices/${n.id}.mp3`, duration, env: envelope(pcm), hash };
  process.stderr.write(`${duration}s\n`);
}

writeFileSync(dataFile, `${JSON.stringify(clips, null, 0)}\n`);
process.stderr.write(`wrote ${Object.keys(clips).length} clips to src/data/voices.json\n`);
