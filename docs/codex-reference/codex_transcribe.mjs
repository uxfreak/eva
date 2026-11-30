// Transcribe an audio file with the ChatGPT/Codex dictation backend, using ~/.codex/auth.json.
// Usage: node codex_transcribe.mjs <audio file> [language]
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, extname } from "node:path";
import { randomUUID } from "node:crypto";

const BASE = "https://chatgpt.com/backend-api";
export function codexAuth() {
  const a = JSON.parse(readFileSync(join(homedir(), ".codex", "auth.json"), "utf8"));
  if (!a.tokens?.access_token) throw new Error("No ChatGPT login in ~/.codex/auth.json; sign in to Codex first");
  return { token: a.tokens.access_token, accountId: a.tokens.account_id };
}
const TYPES = { ".wav": "audio/wav", ".webm": "audio/webm", ".m4a": "audio/mp4", ".mp4": "audio/mp4", ".mp3": "audio/mpeg", ".ogg": "audio/ogg" };

export async function transcribeFile(path, { language } = {}) {
  const { token, accountId } = codexAuth();
  const ext = extname(path).toLowerCase();
  const type = TYPES[ext] ?? "audio/webm";
  const form = new FormData();
  form.append("file", new Blob([readFileSync(path)], { type }), `codex${ext || ".webm"}`);
  if (language) form.append("language", language);
  form.append("dictation_session_id", randomUUID());
  form.append("attempt_id", randomUUID());
  const res = await fetch(`${BASE}/transcribe`, {
    method: "POST", body: form,
    headers: { Authorization: `Bearer ${token}`, ...(accountId ? { "ChatGPT-Account-Id": accountId } : {}) },
  });
  const body = await res.text();
  if (!res.ok) throw new Error(`transcribe ${res.status}: ${body.slice(0, 300)}`);
  return JSON.parse(body).text;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const t0 = performance.now();
  transcribeFile(process.argv[2], { language: process.argv[3] })
    .then(t => console.log(JSON.stringify({ ms: Math.round(performance.now() - t0), text: t })))
    .catch(e => { console.error(String(e.message)); process.exit(1); });
}
