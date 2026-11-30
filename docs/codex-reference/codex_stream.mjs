// Live dictation over the ChatGPT/Codex stream, using ~/.codex/auth.json.
// Usage (test): node codex_stream.mjs <16-bit mono WAV>   -- streams it in real time, prints partials + final.
import { readFileSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { codexAuth } from "./codex_transcribe.mjs";

const URL_ = "wss://chatgpt.com/backend-api/dictation/stream?dictation_surface=composer&client_type=desktop";

// Returns { append(Int16Array|Buffer), finish(): Promise<string>, close() }. onText(text, isFinal) gets the running transcript.
export async function openDictation({ sampleRate, language = null, partials = true, onText = () => {}, onEvent = () => {} }) {
  const { token, accountId } = codexAuth();
  const ws = new WebSocket(URL_, {
    protocols: ["chatgpt-dictation", "codex-desktop"],
    headers: { Authorization: `Bearer ${token}`, ...(accountId ? { "ChatGPT-Account-Id": accountId } : {}) },
  });
  const utts = new Map(); // utterance_id -> {final, partial}
  const text = (withPartial) => [...utts.values()].map(u => u.final?.text ?? (withPartial ? u.partial?.text : null) ?? "")
    .filter(Boolean).join(" ").trim();
  let pending = [], started = false, resolveFinish, rejectFinish, closed = false, fail;
  const finished = new Promise((res, rej) => { resolveFinish = res; rejectFinish = rej; });
  finished.catch(() => {});
  const ready = new Promise((res, rej) => {
    const timer = setTimeout(() => rej(new Error("session.start timed out")), 10000);
    fail = (e) => { clearTimeout(timer); rej(e); rejectFinish(e); };
    ws.addEventListener("open", () => ws.send(JSON.stringify({
      type: "session.start", dictation_session_id: randomUUID(), attempt_id: randomUUID(),
      config: { language, input_audio_format: "pcm16", sample_rate_hz: sampleRate, num_channels: 1,
        max_buffer_size_bytes: 4194304, max_utterance_duration_ms: 30000, session_ttl_ms: 300000,
        provider_mode: "streaming_sse", transcript_delivery_mode: partials ? "segment" : "final_only",
        vad: { type: "server_vad", threshold: 0.5, prefix_padding_ms: 300, silence_duration_ms: 500 } },
    })));
    ws.addEventListener("message", (m) => {
      const e = JSON.parse(m.data); onEvent(e);
      if (e.type === "session.started") { clearTimeout(timer); started = true; pending.forEach(p => ws.send(p)); pending = []; res(); }
      else if (e.type === "transcript.segment" || e.type === "transcript.final") {
        const u = utts.get(e.utterance_id) ?? { final: null, partial: null }; utts.set(e.utterance_id, u);
        if (e.type === "transcript.final") { if (e.revision >= (u.final?.revision ?? 0)) { u.final = e; u.partial = null; } }
        else if (!u.final && e.revision >= (u.partial?.revision ?? 0)) u.partial = e;
        onText(text(true), e.type === "transcript.final");
      } else if (e.type === "session.updated" && e.session?.status === "closed") { closed = true; resolveFinish(text(false) || text(true)); ws.close(); }
      else if (e.type === "transcript.failed" || (e.type === "session.error" && e.fatal)) { fail(new Error(`${e.error.code}: ${e.error.message}`)); ws.close(); }
    });
    ws.addEventListener("error", (ev) => fail(new Error("websocket error " + (ev.message ?? ""))));
    ws.addEventListener("close", (ev) => { if (!closed) fail(new Error(`closed ${ev.code} ${ev.reason}`)); });
  });
  await ready;
  return {
    append(pcm) {
      const b = Buffer.isBuffer(pcm) ? pcm : Buffer.from(pcm.buffer, pcm.byteOffset, pcm.byteLength);
      const msg = JSON.stringify({ type: "audio.append", audio: b.toString("base64") });
      started ? ws.send(msg) : pending.push(msg);
    },
    finish(timeoutMs = 60000) {
      ws.send(JSON.stringify({ type: "session.close" }));
      return Promise.race([finished, new Promise((_, rej) => setTimeout(() => rej(new Error("finish timed out")), timeoutMs))]);
    },
    close() { ws.close(); },
  };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const wav = readFileSync(process.argv[2]);
  const rate = wav.readUInt32LE(24), dataAt = wav.indexOf("data") + 8, pcm = wav.subarray(dataAt);
  const t0 = performance.now(), seen = new Set();
  const d = await openDictation({ sampleRate: rate,
    onEvent: e => { if (!seen.has(e.type)) { seen.add(e.type); console.error(`${Math.round(performance.now()-t0)}ms first ${e.type}`); } },
    onText: (t, fin) => console.error(`  ${fin ? "final" : "partial"}: ${t}`) });
  const chunk = 2048 * 2; // 2048 samples, like the app
  for (let i = 0; i < pcm.length; i += chunk) { d.append(pcm.subarray(i, i + chunk)); await new Promise(r => setTimeout(r, 2048 / rate * 1000)); }
  const tStop = performance.now();
  const text = await d.finish();
  console.log(JSON.stringify({ afterStopMs: Math.round(performance.now() - tStop), text }));
}
