#!/usr/bin/env node
// FrogFirst Host AI Bridge – runs directly on macOS (outside Docker) so it can use the user's
// logged-in AI CLIs and open desktop apps. Zero dependencies; Node >= 20.
//
//   node host-bridge/bridge.mjs [--log logs/bridge.log]
//
// Security: binds 127.0.0.1 by default, Bearer token (timing-safe), prompts never go on the
// command line (stdin or file only), spawn() with argument arrays (no shell), working folders
// restricted to allowed roots with a hard deny list.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const VERSION = '1.0.0';
const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const HOME = os.homedir();
const STARTED_AT = new Date().toISOString();

// ---------------------------------------------------------------- config / .env
function loadDotEnv(file) {
  if (!fs.existsSync(file)) return;
  for (const raw of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const m = line.match(/^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/);
    if (!m) continue;
    let v = m[2].trim();
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) v = v.slice(1, -1);
    else v = v.replace(/\s+#.*$/, '');
    if (process.env[m[1]] === undefined || process.env[m[1]] === '') process.env[m[1]] = v;
  }
}
loadDotEnv(path.join(ROOT, '.env'));

const argv = process.argv.slice(2);
const argVal = (name) => { const i = argv.indexOf(name); return i >= 0 ? argv[i + 1] : undefined; };
const LOG_FILE = argVal('--log') ? path.resolve(argVal('--log')) : null;

const TOKEN = process.env.BRIDGE_TOKEN || '';
const HOST = process.env.BRIDGE_HOST || '127.0.0.1';
const PORT = Number(process.env.BRIDGE_PORT || 7777);
const MAX_CONCURRENT = Math.max(1, Number(process.env.BRIDGE_MAX_CONCURRENT || 3));
const RUN_TIMEOUT_MS = Math.max(1, Number(process.env.BRIDGE_RUN_TIMEOUT_MIN || 60)) * 60_000;
const MAX_LOG = 512 * 1024;
const ROOTS_FILE = path.join(HERE, 'roots.json');
const PLANS_DIR = path.join(HERE, '.plans');

// ---------------------------------------------------------------- logging (5 MB rotation)
function log(...parts) {
  const line = `[${new Date().toISOString()}] ${parts.map((p) => (typeof p === 'string' ? p : JSON.stringify(p))).join(' ')}`;
  console.log(line);
  if (!LOG_FILE) return;
  try {
    fs.mkdirSync(path.dirname(LOG_FILE), { recursive: true });
    if (fs.existsSync(LOG_FILE) && fs.statSync(LOG_FILE).size > 5 * 1024 * 1024) fs.renameSync(LOG_FILE, `${LOG_FILE}.1`);
    fs.appendFileSync(LOG_FILE, `${line}\n`);
  } catch { /* logging must never crash the bridge */ }
}

if (TOKEN.length < 16 || TOKEN.startsWith('change-me')) {
  log('FATAL: BRIDGE_TOKEN is missing or weak (needs >= 16 chars, not "change-me…"). Run scripts/setup.sh to generate one.');
  process.exit(1);
}

// ---------------------------------------------------------------- PATH (launchd has a tiny PATH)
function fullPath() {
  const extra = [
    '/opt/homebrew/bin', '/opt/homebrew/sbin', '/usr/local/bin', path.join(HOME, '.local/bin'), path.join(HOME, '.npm-global/bin'),
    path.join(HOME, '.bun/bin'), path.join(HOME, '.volta/bin'), path.join(HOME, '.cargo/bin'), '/usr/bin', '/bin', '/usr/sbin', '/sbin',
  ];
  const nvm = process.env.NVM_BIN ? [process.env.NVM_BIN] : [];
  const parts = [...(process.env.PATH || '').split(':'), ...nvm, ...extra].filter(Boolean);
  return [...new Set(parts)].join(':');
}
process.env.PATH = fullPath();

// ---------------------------------------------------------------- helpers
const expandHome = (p) => String(p || '').trim()
  .replace(/^~(?=$|\/)/, HOME)
  .replace(/\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?/g, (_, v) => process.env[v] ?? '');
const realOrResolve = (p) => { const r = path.resolve(expandHome(p)); try { return fs.realpathSync(r); } catch { return r; } };
const isInside = (child, parent) => child === parent || child.startsWith(parent.endsWith('/') ? parent : `${parent}/`);

class HttpError extends Error {
  constructor(status, code, message, extra = {}) { super(message); this.status = status; this.code = code; this.extra = extra; }
}

function which(cmd) {
  const r = spawnSync('/bin/sh', ['-c', 'command -v "$1"', 'sh', cmd], { env: process.env, encoding: 'utf8', timeout: 5000 });
  const out = (r.stdout || '').trim();
  return r.status === 0 && out.startsWith('/') ? out : null;
}

function runQuick(file, args, timeout = 8000) {
  const r = spawnSync(file, args, { env: process.env, encoding: 'utf8', timeout, maxBuffer: 2 * 1024 * 1024 });
  return `${r.stdout || ''}${r.stderr || ''}`;
}

async function fetchJson(url, ms = 1500) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), ms);
  try {
    const res = await fetch(url, { signal: ctl.signal });
    return res.ok ? await res.json() : null;
  } catch { return null; } finally { clearTimeout(timer); }
}

function findApp(names) {
  for (const dir of ['/Applications', path.join(HOME, 'Applications')]) {
    for (const n of names) {
      const p = path.join(dir, `${n}.app`);
      if (fs.existsSync(p)) return p;
    }
  }
  return null;
}

// ---------------------------------------------------------------- agent detection
const CLI_DEFS = [
  { id: 'codex', name: 'Codex CLI', vendor: 'OpenAI', bin: 'codex', install: 'npm i -g @openai/codex   # then: codex login (ChatGPT plan)' },
  { id: 'claude', name: 'Claude Code', vendor: 'Anthropic', bin: 'claude', install: 'npm i -g @anthropic-ai/claude-code   # then: claude → /login' },
  { id: 'agy', name: 'Antigravity CLI', vendor: 'Google', bin: 'agy', install: 'Install Google Antigravity, then enable the `agy` command-line tool' },
  { id: 'gemini', name: 'Gemini CLI', vendor: 'Google', bin: 'gemini', install: 'npm i -g @google/gemini-cli   # needs GEMINI_API_KEY (personal Google accounts no longer work)' },
];
const APP_DEFS = [
  { id: 'chatgpt-desktop', name: 'ChatGPT Desktop', vendor: 'OpenAI', apps: ['ChatGPT'], install: 'https://openai.com/chatgpt/desktop/' },
  { id: 'antigravity', name: 'Antigravity IDE', vendor: 'Google', apps: ['Antigravity'], install: 'https://antigravity.google/' },
];

let agentsCache = null;
const helpCache = new Map(); // bin path -> help text (for flag support checks)

function supports(agent, flag) {
  const help = helpCache.get(agent?.path) || '';
  return !help || help.includes(flag); // unknown help → assume supported
}

async function scanAgents() {
  const agents = [];
  for (const def of CLI_DEFS) {
    const p = which(def.bin);
    const a = { id: def.id, name: def.name, vendor: def.vendor, kind: 'cli', mode: 'auto', installed: !!p, available: !!p, path: p, version: null, note: '', install: def.install };
    if (p) {
      a.version = runQuick(p, ['--version']).split('\n').find((l) => l.trim())?.trim().slice(0, 80) || null;
      const help = runQuick(p, ['--help']) + (def.id === 'codex' ? runQuick(p, ['exec', '--help']) : '');
      helpCache.set(p, help);
    }
    if (def.id === 'gemini' && p) {
      const hasKey = ['GEMINI_API_KEY', 'GOOGLE_API_KEY', 'GOOGLE_GENAI_USE_VERTEXAI'].some((k) => process.env[k]);
      if (!hasKey) {
        a.available = false;
        a.note = 'Since 18 Jun 2026 Gemini CLI no longer accepts personal Google accounts. Set GEMINI_API_KEY in .env or use Antigravity CLI (agy).';
      }
    }
    if (def.id === 'claude') a.note = 'Runs `claude -p`. Also powers the daily plan and ✨ suggestions.';
    if (def.id === 'codex') a.note = 'Runs `codex exec` (ChatGPT plan login).';
    if (def.id === 'agy') a.note = 'Task is written to .frogfirst/tasks/<run>.md in the working folder.';
    agents.push(a);
  }
  for (const def of APP_DEFS) {
    const p = findApp(def.apps);
    agents.push({
      id: def.id, name: def.name, vendor: def.vendor, kind: 'app', mode: 'handoff', installed: !!p, available: !!p, path: p, version: null,
      note: def.id === 'antigravity'
        ? 'Opens the folder + task file in Antigravity and copies the prompt. Completes when <run>.result.md appears.'
        : 'Copies the prompt and opens the app. Paste the answer back into FrogFirst.',
      install: def.install,
    });
  }
  const ollama = await fetchJson('http://127.0.0.1:11434/api/tags');
  agents.push({
    id: 'ollama', name: 'Ollama', vendor: 'Local', kind: 'server', mode: 'auto', installed: !!ollama || !!which('ollama'), available: !!ollama?.models?.length,
    path: 'http://127.0.0.1:11434', version: null, models: (ollama?.models || []).map((m) => m.name),
    note: ollama ? (ollama.models?.length ? '' : 'No models pulled yet: ollama pull llama3.2') : 'Not running on :11434', install: 'brew install ollama && ollama serve',
  });
  const lms = await fetchJson('http://127.0.0.1:1234/v1/models');
  agents.push({
    id: 'lmstudio', name: 'LM Studio', vendor: 'Local', kind: 'server', mode: 'auto', installed: !!lms || !!findApp(['LM Studio']), available: !!lms?.data?.length,
    path: 'http://127.0.0.1:1234', version: null, models: (lms?.data || []).map((m) => m.id),
    note: lms ? '' : 'Local server not running on :1234', install: 'https://lmstudio.ai/ → Developer → Start server',
  });
  agentsCache = { scannedAt: new Date().toISOString(), agents };
  log('agents scanned:', agents.filter((a) => a.available).map((a) => a.id).join(', ') || '(none)');
  return agentsCache;
}

async function getAgents(rescan = false) {
  if (!agentsCache || rescan) await scanAgents();
  return agentsCache;
}

// ---------------------------------------------------------------- allowed roots
const DENY_EXACT = ['/', HOME].map((p) => realOrResolve(p));
const DENY_TREE = ['/System', '/Library', '/Applications', '/usr', '/private', '/bin', '/sbin', '/etc', '/var',
  path.join(HOME, 'Library'), path.join(HOME, '.ssh'), path.join(HOME, '.aws'), path.join(HOME, '.kube'),
  path.join(HOME, '.gnupg'), path.join(HOME, '.azure')].map((p) => realOrResolve(p));

function deniedReason(p) {
  if (DENY_EXACT.includes(p)) return `${p} is too broad`;
  const hit = DENY_TREE.find((d) => isInside(p, d));
  return hit ? `${hit} is protected` : null;
}

function readUserRoots() {
  try { return JSON.parse(fs.readFileSync(ROOTS_FILE, 'utf8')).filter((x) => typeof x === 'string'); } catch { return []; }
}
function writeUserRoots(list) {
  fs.writeFileSync(ROOTS_FILE, `${JSON.stringify([...new Set(list)], null, 2)}\n`, { mode: 0o600 });
}
function envRoots() {
  return String(process.env.BRIDGE_ALLOWED_ROOTS || '~/Projects').split(',').map((s) => s.trim()).filter(Boolean);
}
function listRoots() {
  const out = [];
  const seen = new Set();
  for (const [source, list] of [['env', envRoots()], ['user', readUserRoots()]]) {
    for (const raw of list) {
      const p = realOrResolve(raw);
      if (seen.has(p)) continue;
      seen.add(p);
      out.push({ path: p, source, exists: fs.existsSync(p), denied: deniedReason(p) });
    }
  }
  return out;
}

function addRoot(raw) {
  const p = realOrResolve(raw);
  if (!fs.existsSync(p) || !fs.statSync(p).isDirectory()) throw new HttpError(400, 'workdir_missing', `Folder does not exist: ${p}`, { workdir: p });
  const why = deniedReason(p);
  if (why) throw new HttpError(403, 'denied_path', `Not allowed: ${why}`, { workdir: p });
  writeUserRoots([...readUserRoots(), p]);
  log('root added', p);
  return p;
}

function removeRoot(raw) {
  const p = realOrResolve(raw);
  const before = readUserRoots();
  const after = before.filter((r) => realOrResolve(r) !== p);
  if (after.length === before.length) {
    if (listRoots().some((r) => r.path === p && r.source === 'env')) throw new HttpError(400, 'env_root', 'This folder comes from BRIDGE_ALLOWED_ROOTS in .env – edit .env to remove it');
    throw new HttpError(404, 'not_found', 'Folder is not in the allowed list');
  }
  writeUserRoots(after);
  log('root removed', p);
}

/** Validate a working folder: must exist, not be protected, and live inside an allowed root. */
function checkWorkdir(raw) {
  if (!raw) throw new HttpError(400, 'workdir_required', 'A working folder is required for this agent');
  const p = realOrResolve(raw);
  const why = deniedReason(p);
  if (why) throw new HttpError(403, 'denied_path', `Not allowed: ${why}`, { workdir: p });
  if (!fs.existsSync(p) || !fs.statSync(p).isDirectory()) throw new HttpError(400, 'workdir_missing', `Folder does not exist: ${p}`, { workdir: p });
  const roots = listRoots().filter((r) => r.exists && !r.denied).map((r) => r.path);
  if (!roots.some((r) => isInside(p, r))) {
    throw new HttpError(403, 'outside_roots', `Folder is outside the allowed roots: ${p}`, { workdir: p, allowable: roots });
  }
  return p;
}

// ---------------------------------------------------------------- runs
const runs = new Map(); // id -> run
const queue = [];
let active = 0;

function newRun(id, fields) {
  const run = {
    id, status: 'queued', log: '', dropped: 0, exitCode: null, error: '', hint: '', createdAt: new Date().toISOString(),
    startedAt: null, endedAt: null, child: null, timer: null, watcher: null, ...fields,
  };
  runs.set(id, run);
  return run;
}

function append(run, text) {
  if (!text) return;
  run.log += text;
  if (run.log.length > MAX_LOG) {
    const cut = run.log.length - MAX_LOG;
    run.log = run.log.slice(cut);
    run.dropped += cut;
  }
}

function finish(run, status, extra = {}) {
  if (['completed', 'failed', 'cancelled'].includes(run.status)) return;
  Object.assign(run, { status, endedAt: new Date().toISOString(), ...extra });
  clearTimeout(run.timer);
  if (run.watcher) clearInterval(run.watcher);
  run.child = null;
  if (run.slot) { run.slot = false; active--; pump(); }
  log(`run ${run.id} ${status}`, extra.error ? `– ${extra.error.split('\n')[0]}` : '');
}

/** Recognise common failures and suggest a fix. */
function hintFor(agentId, text) {
  const t = text || '';
  if (agentId === 'claude' && /not logged in|please run \/login|invalid api key|oauth token|authentication_error|401/i.test(t)) {
    return '💡 Claude CLI is not logged in for background use. Run `claude` in Terminal then `/login`, or run `claude setup-token` and put the token in CLAUDE_CODE_OAUTH_TOKEN in .env, then ./scripts/bridge.sh restart.';
  }
  if (agentId === 'gemini' && /IneligibleTier|not eligible|GEMINI_API_KEY|auth/i.test(t)) {
    return '💡 Gemini CLI no longer works with personal Google accounts. Use Antigravity CLI (agy) instead, or set GEMINI_API_KEY in .env.';
  }
  if (agentId === 'gemini' && /trust/i.test(t)) return '💡 This folder is not trusted yet: run `gemini` once inside it in Terminal and choose "Trust".';
  if (['agy', 'codex'].includes(agentId) && /not logged in|login|unauthori[sz]ed|401|sign in/i.test(t)) {
    return agentId === 'codex' ? '💡 Codex is not logged in: run `codex login` in Terminal (ChatGPT plan).' : '💡 Antigravity CLI is not signed in: open Antigravity / run `agy` in Terminal and sign in.';
  }
  if (/ENOENT|command not found/i.test(t)) return '💡 The CLI was not found on PATH. Re-scan agents in AI Hub; if you use launchd, reinstall with ./scripts/bridge.sh install.';
  if (/operation not permitted|EPERM/i.test(t)) return '💡 macOS blocked file access. Grant Full Disk Access (or Desktop/Documents access) to the node / CLI binary in System Settings → Privacy & Security.';
  return '';
}

function tail(text, n = 4) {
  return (text || '').trimEnd().split('\n').slice(-n).join('\n');
}

function buildCli(agent, run) {
  const a = [];
  switch (agent.id) {
    case 'codex':
      return { cmd: agent.path, args: ['exec', '--skip-git-repo-check', '--color', 'never', '--sandbox', run.allowWrite ? 'workspace-write' : 'read-only', '-'], stdin: run.prompt };
    case 'claude':
      a.push('-p', '--output-format', 'text');
      if (run.model) a.push('--model', run.model);
      if (run.allowWrite) a.push('--permission-mode', 'acceptEdits');
      else if (supports(agent, '--disallowedTools')) a.push('--disallowedTools', 'Edit', 'Write', 'NotebookEdit', 'Bash');
      if (run.purpose === 'plan' && supports(agent, '--no-session-persistence')) a.push('--no-session-persistence');
      return { cmd: agent.path, args: a, stdin: run.prompt };
    case 'agy': {
      const rel = writeTaskFile(run);
      if (run.allowWrite) a.push('--dangerously-skip-permissions');
      a.push(...String(process.env.BRIDGE_AGY_EXTRA_ARGS || '').split(/\s+/).filter(Boolean));
      a.push('-p', `Read the task file ${rel} in the current folder and carry it out. End with a short summary.`);
      return { cmd: agent.path, args: a, stdin: null };
    }
    case 'gemini':
      if (run.allowWrite) a.push('--approval-mode', 'auto_edit');
      return { cmd: agent.path, args: a, stdin: run.prompt };
    default:
      throw new HttpError(400, 'unsupported_agent', `Agent ${agent.id} cannot run as a CLI`);
  }
}

function writeTaskFile(run, extra = '') {
  const dir = path.join(run.cwd, '.frogfirst', 'tasks');
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, `${run.id}.md`);
  fs.writeFileSync(file, `${run.prompt}\n${extra}`);
  return path.relative(run.cwd, file);
}

function startCli(run, agent) {
  const { cmd, args, stdin } = buildCli(agent, run);
  log(`run ${run.id} start ${agent.id} in ${run.cwd}:`, [cmd, ...args].map((x) => (x.length > 60 ? `${x.slice(0, 57)}…` : x)).join(' '));
  const child = spawn(cmd, args, { cwd: run.cwd, env: process.env, detached: true, stdio: [stdin != null ? 'pipe' : 'ignore', 'pipe', 'pipe'] });
  run.child = child;
  run.pid = child.pid;
  child.stdout.on('data', (d) => append(run, d.toString()));
  child.stderr.on('data', (d) => append(run, d.toString()));
  child.on('error', (err) => finish(run, 'failed', { error: `${err.message}`, hint: hintFor(agent.id, err.message) }));
  child.on('close', (code, signal) => {
    if (run.status === 'cancelled') return;
    if (code === 0) return finish(run, 'completed', { exitCode: 0 });
    const msg = signal ? `killed by ${signal}` : `exit code ${code}`;
    finish(run, 'failed', { exitCode: code, error: `${msg}: ${tail(run.log) || '(no output)'}`, hint: hintFor(agent.id, run.log) });
  });
  if (stdin != null) {
    child.stdin.on('error', () => {});
    child.stdin.end(stdin);
  }
}

async function startHttp(run, agent) {
  const ctl = new AbortController();
  run.abort = ctl;
  const models = agent.models || [];
  const model = run.model && models.includes(run.model) ? run.model : models[0];
  if (!model) throw new HttpError(400, 'no_model', `${agent.name} has no models available`);
  append(run, `[${agent.name} · ${model}]\n`);
  const isOllama = agent.id === 'ollama';
  const url = isOllama ? 'http://127.0.0.1:11434/api/generate' : 'http://127.0.0.1:1234/v1/chat/completions';
  const body = isOllama ? { model, prompt: run.prompt, stream: true } : { model, stream: true, messages: [{ role: 'user', content: run.prompt }] };
  (async () => {
    try {
      const res = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal: ctl.signal });
      if (!res.ok) throw new Error(`HTTP ${res.status}: ${(await res.text()).slice(0, 300)}`);
      const decoder = new TextDecoder();
      let buf = '';
      for await (const chunk of res.body) {
        buf += decoder.decode(chunk, { stream: true });
        let i;
        while ((i = buf.indexOf('\n')) >= 0) {
          const line = buf.slice(0, i).trim();
          buf = buf.slice(i + 1);
          if (!line) continue;
          const data = line.startsWith('data:') ? line.slice(5).trim() : line;
          if (data === '[DONE]') continue;
          try {
            const j = JSON.parse(data);
            append(run, isOllama ? (j.response || '') : (j.choices?.[0]?.delta?.content || ''));
          } catch { /* partial line */ }
        }
      }
      finish(run, 'completed', { exitCode: 0 });
    } catch (err) {
      if (run.status !== 'cancelled') finish(run, 'failed', { error: err.message });
    }
  })();
}

function copyToClipboard(text) {
  const r = spawnSync('pbcopy', [], { input: text, timeout: 5000 });
  return r.status === 0;
}
function openApp(args) {
  const r = spawnSync('open', args, { encoding: 'utf8', timeout: 15000 });
  if (r.status !== 0) throw new Error((r.stderr || 'open failed').trim());
}

function startHandoff(run, agent) {
  if (agent.id === 'chatgpt-desktop') {
    copyToClipboard(run.prompt);
    openApp(['-a', 'ChatGPT']);
    append(run, 'Prompt copied to the clipboard and ChatGPT opened. Paste it (⌘V), then paste the answer back into FrogFirst.\n');
  } else if (agent.id === 'antigravity') {
    const resultRel = path.join('.frogfirst', 'tasks', `${run.id}.result.md`);
    const rel = writeTaskFile(run, `\n---\nWhen you are done, write your final summary to \`${resultRel}\` (relative to the project folder).\n`);
    copyToClipboard(`Read ${rel} and carry it out. When done, write the summary to ${resultRel}.`);
    openApp(['-a', 'Antigravity', run.cwd, path.join(run.cwd, rel)]);
    append(run, `Opened Antigravity with ${rel}. Instruction copied to the clipboard.\nWaiting for ${resultRel} …\n`);
    const resultFile = path.join(run.cwd, resultRel);
    run.watcher = setInterval(() => {
      if (!fs.existsSync(resultFile)) return;
      try { append(run, `\n${fs.readFileSync(resultFile, 'utf8')}`); } catch { /* retry next tick */ return; }
      finish(run, 'completed', { exitCode: 0 });
    }, 3000);
  }
  run.status = 'handoff';
}

function pump() {
  while (active < MAX_CONCURRENT && queue.length) {
    const { run, agent } = queue.shift();
    if (run.status !== 'queued') continue;
    active++;
    run.slot = true;
    run.status = 'running';
    run.startedAt = new Date().toISOString();
    run.timer = setTimeout(() => {
      append(run, `\n[FrogFirst] Timed out after ${RUN_TIMEOUT_MS / 60000} min\n`);
      killRun(run);
      finish(run, 'failed', { error: `Timed out after ${RUN_TIMEOUT_MS / 60000} minutes: ${tail(run.log)}` });
    }, RUN_TIMEOUT_MS);
    try {
      if (agent.kind === 'cli') startCli(run, agent);
      else if (agent.kind === 'server') startHttp(run, agent).catch((err) => finish(run, 'failed', { error: err.message }));
    } catch (err) {
      finish(run, 'failed', { error: err.message, hint: hintFor(agent.id, err.message) });
    }
  }
}

function killRun(run) {
  if (run.abort) run.abort.abort();
  const pid = run.child?.pid;
  if (!pid) return;
  try { process.kill(-pid, 'SIGTERM'); } catch { /* already gone */ }
  setTimeout(() => { try { process.kill(-pid, 'SIGKILL'); } catch { /* gone */ } }, 5000).unref();
}

async function createRun(body) {
  const { agentId, prompt, workdir, allowWrite = false, model = '', purpose = 'task', title = '' } = body || {};
  const id = String(body?.id || crypto.randomUUID()).replace(/[^A-Za-z0-9_-]/g, '').slice(0, 64);
  if (!id) throw new HttpError(400, 'bad_request', 'Invalid run id');
  if (runs.has(id)) throw new HttpError(409, 'duplicate_run', `Run ${id} already exists`);
  if (!prompt || typeof prompt !== 'string') throw new HttpError(400, 'bad_request', 'prompt is required');
  const { agents } = await getAgents();
  const agent = agents.find((a) => a.id === agentId);
  if (!agent) throw new HttpError(400, 'unknown_agent', `Unknown agent: ${agentId}`);
  if (!agent.available) {
    const why = agent.installed ? (agent.note || 'installed but not usable') : 'not installed';
    throw new HttpError(409, 'agent_unavailable', `${agent.name} is not available: ${why}`, { install: agent.install });
  }

  let cwd;
  if (purpose === 'plan') {
    if (agent.id !== 'claude') throw new HttpError(400, 'bad_request', 'Planning runs use Claude Code only');
    fs.mkdirSync(PLANS_DIR, { recursive: true });
    cwd = PLANS_DIR;
  } else if (agent.kind === 'cli' || agent.id === 'antigravity') {
    cwd = checkWorkdir(workdir);
  } else {
    cwd = HOME;
  }
  const run = newRun(id, { agentId: agent.id, agentName: agent.name, mode: agent.mode, prompt, cwd, allowWrite: purpose === 'plan' ? false : !!allowWrite, model, purpose, title });
  if (agent.mode === 'handoff') {
    run.startedAt = new Date().toISOString();
    try { startHandoff(run, agent); } catch (err) { finish(run, 'failed', { error: err.message }); }
  } else {
    queue.push({ run, agent });
    pump();
  }
  return publicRun(run);
}

function publicRun(run, since = 0) {
  const total = run.dropped + run.log.length;
  const from = Math.max(0, Number(since) - run.dropped);
  return {
    id: run.id, agentId: run.agentId, agentName: run.agentName, mode: run.mode, status: run.status, purpose: run.purpose,
    workdir: run.cwd, allowWrite: run.allowWrite, exitCode: run.exitCode, error: run.error, hint: run.hint,
    createdAt: run.createdAt, startedAt: run.startedAt, endedAt: run.endedAt,
    output: Number(since) > total ? '' : run.log.slice(from), offset: total, truncated: Number(since) < run.dropped,
    queuePosition: run.status === 'queued' ? queue.findIndex((q) => q.run.id === run.id) + 1 : 0,
  };
}

// forget finished runs after 24 h
setInterval(() => {
  const cutoff = Date.now() - 24 * 3600_000;
  for (const [id, r] of runs) if (r.endedAt && new Date(r.endedAt).getTime() < cutoff) runs.delete(id);
}, 3600_000).unref();

// ---------------------------------------------------------------- folder picker (osascript)
let picking = null;
function pickFolder() {
  if (picking) throw new HttpError(409, 'busy', 'A folder picker is already open on the Mac');
  picking = new Promise((resolve) => {
    const script = 'POSIX path of (choose folder with prompt "FrogFirst – chọn thư mục làm việc cho AI")';
    const child = spawn('osascript', ['-e', script], { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = ''; let err = '';
    child.stdout.on('data', (d) => { out += d; });
    child.stderr.on('data', (d) => { err += d; });
    const timer = setTimeout(() => child.kill('SIGTERM'), 5 * 60_000);
    child.on('close', (code) => {
      clearTimeout(timer);
      picking = null;
      if (code !== 0) return resolve({ cancelled: true, error: /-128|cancel/i.test(err) ? '' : err.trim() });
      const p = out.trim().replace(/\/$/, '');
      try { resolve({ path: addRoot(p), added: true }); } catch (e) { resolve({ cancelled: false, error: e.message, code: e.code }); }
    });
  });
  return picking;
}

// ---------------------------------------------------------------- HTTP server
function authOk(req) {
  const h = req.headers.authorization || '';
  const got = Buffer.from(h.startsWith('Bearer ') ? h.slice(7) : '');
  const want = Buffer.from(TOKEN);
  return got.length === want.length && crypto.timingSafeEqual(got, want);
}

function send(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(body);
}

async function readBody(req) {
  let size = 0;
  const chunks = [];
  for await (const c of req) {
    size += c.length;
    if (size > 5 * 1024 * 1024) throw new HttpError(413, 'too_large', 'Request body too large');
    chunks.push(c);
  }
  if (!chunks.length) return {};
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch { throw new HttpError(400, 'invalid_json', 'Invalid JSON body'); }
}

async function route(req, res) {
  const url = new URL(req.url, 'http://localhost');
  const p = url.pathname.replace(/\/+$/, '') || '/';
  const m = req.method;

  if (p === '/health') {
    return send(res, 200, { ok: true, app: 'FrogFirst bridge', version: VERSION, pid: process.pid, startedAt: STARTED_AT, host: HOST, port: PORT, node: process.version, active, queued: queue.length });
  }
  if (!authOk(req)) return send(res, 401, { error: 'Missing or invalid bearer token', code: 'unauthorized' });

  if (m === 'GET' && p === '/agents') return send(res, 200, await getAgents(url.searchParams.get('rescan') === '1'));

  if (p === '/runs' && m === 'POST') return send(res, 201, await createRun(await readBody(req)));
  if (p === '/runs' && m === 'GET') return send(res, 200, [...runs.values()].map((r) => ({ ...publicRun(r), output: undefined })));
  const runMatch = p.match(/^\/runs\/([A-Za-z0-9_-]+)(\/cancel)?$/);
  if (runMatch) {
    const run = runs.get(runMatch[1]);
    if (!run) return send(res, 404, { error: `Run ${runMatch[1]} not found (the bridge may have restarted)`, code: 'run_not_found' });
    if (runMatch[2] && m === 'POST') {
      if (!['completed', 'failed', 'cancelled'].includes(run.status)) {
        const qi = queue.findIndex((q) => q.run.id === run.id);
        if (qi >= 0) queue.splice(qi, 1);
        killRun(run);
        finish(run, 'cancelled', { error: 'Cancelled by user' });
      }
      return send(res, 200, publicRun(run));
    }
    if (m === 'GET') return send(res, 200, publicRun(run, url.searchParams.get('since') || 0));
  }

  if (p === '/roots') {
    if (m === 'GET') return send(res, 200, { roots: listRoots(), deny: [...DENY_EXACT, ...DENY_TREE] });
    if (m === 'POST') { const b = await readBody(req); return send(res, 201, { path: addRoot(b.path), roots: listRoots() }); }
    if (m === 'DELETE') { const b = await readBody(req); removeRoot(b.path || url.searchParams.get('path')); return send(res, 200, { roots: listRoots() }); }
  }
  if (p === '/pick-folder' && m === 'POST') return send(res, 200, await pickFolder());

  return send(res, 404, { error: `No route ${m} ${p}`, code: 'not_found' });
}

const server = http.createServer((req, res) => {
  route(req, res).catch((err) => {
    if (err instanceof HttpError) return send(res, err.status, { error: err.message, code: err.code, ...err.extra });
    log('ERROR', req.method, req.url, err.stack || err.message);
    return send(res, 500, { error: err.message || 'Internal error', code: 'internal' });
  });
});

server.on('error', (err) => {
  if (err.code === 'EADDRINUSE') log(`FATAL: port ${PORT} is already in use. Check with: lsof -iTCP:${PORT} -sTCP:LISTEN`);
  else log('FATAL server error:', err.message);
  process.exit(1);
});

server.listen(PORT, HOST, () => {
  log(`FrogFirst bridge ${VERSION} listening on http://${HOST}:${PORT} (pid ${process.pid}, node ${process.version})`);
  log('allowed roots:', listRoots().map((r) => `${r.path}${r.exists ? '' : ' (missing)'}${r.denied ? ' (DENIED)' : ''}`).join(', '));
  scanAgents().catch((err) => log('agent scan failed:', err.message));
});

// ---------------------------------------------------------------- lifecycle
function shutdown(sig) {
  log(`${sig} received – stopping ${[...runs.values()].filter((r) => r.child).length} running process(es)`);
  for (const r of runs.values()) if (r.child) killRun(r);
  server.close();
  setTimeout(() => process.exit(0), 600).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
process.on('uncaughtException', (err) => log('uncaughtException:', err.stack || err.message));
process.on('unhandledRejection', (err) => log('unhandledRejection:', err?.stack || String(err)));
