// The box's own small web service. Caddy is the only way in, over a private
// socket that the browser inside the box cannot reach, and Caddy checks the
// login first:
//   /box/agent  people (desktop login): a page that turns Claude's access
//               on or off, made for a phone
//   /box/mcp    Claude (Claude's login): an MCP server with one tool,
//               hand_to_person, and the rules for using the box
// Usage: node helper.js <socket path>
'use strict';

const http = require('node:http');
const fs = require('node:fs');
const { execFile } = require('node:child_process');

const SOCKET = process.argv[2] || '/run/box/helper.sock';
const AGENT = process.env.BOX_AGENT_CMD || '/usr/bin/box-agent';
const CDP = process.env.BOX_CDP || 'http://127.0.0.1:9222';
const HOST = process.env.BOX_HOSTNAME || 'none';
const PORT = process.env.BOX_LOCAL_PORT || '8080';
const MAX_BODY = 1024 * 1024;

function boxLink() {
  return HOST && HOST !== 'none' ? `https://${HOST}/` : `http://localhost:${PORT}/`;
}

function agent(arg) {
  return new Promise((resolve, reject) => {
    execFile(AGENT, [arg], { timeout: 15000 }, (err, stdout, stderr) =>
      err ? reject(new Error((stderr || err.message).trim())) : resolve(stdout.trim()));
  });
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) { reject(new Error('too large')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

function send(res, status, type, body, extra = {}) {
  res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store', ...extra });
  res.end(body);
}

// --- /box/agent: the switch page ------------------------------------------

// The login is a browser-remembered basic login, so another site could try
// to submit this form on the person's behalf. Only accept forms sent from
// this page itself.
function sameOrigin(req) {
  const site = req.headers['sec-fetch-site'];
  if (site) return site === 'same-origin';
  const origin = req.headers.origin;
  if (!origin) return false;
  try { return new URL(origin).host === req.headers.host; } catch { return false; }
}

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

function page(state, note) {
  const on = state === 'on';
  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Claude's access</title>
<style>
  body { font: 17px/1.5 system-ui, sans-serif; margin: 0 auto; max-width: 28rem; padding: 1.5rem; }
  .state { font-size: 1.4rem; font-weight: 600; }
  button { font: inherit; width: 100%; padding: 0.9rem; margin-top: 1rem; border-radius: 0.5rem;
           border: 1px solid #888; background: #f4f4f4; }
  .note { background: #eef6ee; padding: 0.6rem 0.8rem; border-radius: 0.4rem; }
  p.small { color: #555; font-size: 0.9rem; }
</style></head><body>
<h1>Claude's access</h1>
${note ? `<p class="note">${esc(note)}</p>` : ''}
<p class="state">Claude's access is ${on ? 'on' : 'off'}.</p>
<p>${on
    ? 'Claude can use this browser. Turn it off before signing in to Google, which can refuse sign-ins while it is on.'
    : 'Claude cannot use this browser. Turn it back on when you have finished signing in.'}</p>
<form method="post" action="/box/agent">
  <input type="hidden" name="access" value="${on ? 'off' : 'on'}">
  <button type="submit">Turn Claude's access ${on ? 'off' : 'on'}</button>
</form>
<p class="small">Switching restarts the browser; its tabs reopen within a few seconds.
<a href="/">Open the browser</a></p>
</body></html>`;
}

const PAGE_HEADERS = {
  'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
  'X-Frame-Options': 'DENY',
};

async function handleAgent(req, res) {
  if (req.method === 'GET') {
    const state = await agent('status');
    const note = new URL(req.url, 'http://x').searchParams.get('switched') ? `Switched ${state}.` : '';
    return send(res, 200, 'text/html; charset=utf-8', page(state, note), PAGE_HEADERS);
  }
  if (req.method === 'POST') {
    if (!sameOrigin(req)) return send(res, 403, 'text/plain', 'Refused: this form only works from its own page.\n');
    const access = new URLSearchParams(await readBody(req)).get('access');
    if (access !== 'on' && access !== 'off') return send(res, 400, 'text/plain', 'access must be on or off\n');
    await agent(access);
    return send(res, 303, 'text/plain', 'Switched.\n', { Location: '/box/agent?switched=1' });
  }
  return send(res, 405, 'text/plain', 'Method not allowed\n', { Allow: 'GET, POST' });
}

// --- /box/mcp: MCP over streamable HTTP, stateless, JSON responses ---------

const VERSIONS = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05'];

const INSTRUCTIONS = `This browser box is a persistent Chromium signed in to real accounts, which people also use through a web desktop. Drive it with the box's Playwright tools. Rules:
- Act only in tabs you opened, unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of a password manager.
- Fill in forms, but stop before submitting a payment, signature, or attestation: a person does that step.
- When a site shows a CAPTCHA, a sign-in, a "verify it's you" check, or anything else only the account owner should do, do not try to get past it. Call hand_to_person, give the person the link it returns, and wait until they say they are done.
- Never ask anyone for a password in the chat.`;

const TOOLS = [{
  name: 'hand_to_person',
  title: 'Hand the browser to a person',
  description: 'Use when a page needs a person: a CAPTCHA, a sign-in, a "verify it\'s you" or new-device check, or a final submit, payment, or signature. Brings the tab to the front of the box\'s browser and returns a link that opens the box, from a phone or a computer, on that tab. Give the person the link and the reason, then wait for them to say they are done before continuing.',
  inputSchema: {
    type: 'object',
    properties: {
      reason: { type: 'string', description: 'What the person needs to do, in a few words, e.g. "solve the CAPTCHA on the sign-in page".' },
      url: { type: 'string', description: 'The address or title of the tab that needs them, or a distinctive part of either. Without it, no tab is brought forward.' },
    },
    required: ['reason'],
    additionalProperties: false,
  },
  annotations: { readOnlyHint: false, destructiveHint: false, openWorldHint: false },
}];

async function bringToFront(want) {
  const list = await (await fetch(`${CDP}/json/list`, { signal: AbortSignal.timeout(5000) })).json();
  const pages = list.filter((t) => t.type === 'page');
  const tab = pages.find((t) => t.url === want) || pages.find((t) => t.url.includes(want))
    || pages.find((t) => (t.title || '').includes(want));
  if (!tab) return { ok: false, why: `no open tab's address or title contains "${want}"` };
  await fetch(`${CDP}/json/activate/${encodeURIComponent(tab.id)}`, { signal: AbortSignal.timeout(5000) });
  return { ok: true, title: tab.title || tab.url };
}

async function handToPerson(args) {
  const reason = typeof args.reason === 'string' ? args.reason.trim() : '';
  if (!reason) return { isError: true, content: [{ type: 'text', text: 'reason is required: say what the person needs to do.' }] };
  let tabLine = 'No tab was named, so ask them to find the right tab.';
  if (typeof args.url === 'string' && args.url.trim()) {
    try {
      const r = await bringToFront(args.url.trim());
      tabLine = r.ok ? `The tab "${r.title}" is now in front.` : `Could not bring the tab forward: ${r.why}. Ask them to find it.`;
    } catch (e) {
      tabLine = `Could not reach the browser to bring the tab forward (${e.message}); Claude's access may be off. Ask them to find the tab.`;
    }
  }
  const local = HOST === 'none' ? ' This box is reachable only on its own computer.' : '';
  return {
    content: [{
      type: 'text',
      text: `Tell the person: "${reason}" and give them this link to the box: ${boxLink()}${local}\n${tabLine}\nThey sign in with the box's desktop login if asked. Wait until they say they are done, then check the page before continuing.`,
    }],
  };
}

async function rpc(msg) {
  if (!msg || typeof msg !== 'object' || msg.jsonrpc !== '2.0') {
    return { jsonrpc: '2.0', id: null, error: { code: -32600, message: 'Invalid request' } };
  }
  if (msg.id === undefined || msg.method === undefined) return null; // notification or response
  const ok = (result) => ({ jsonrpc: '2.0', id: msg.id, result });
  const params = msg.params || {};
  switch (msg.method) {
    case 'initialize':
      return ok({
        protocolVersion: VERSIONS.includes(params.protocolVersion) ? params.protocolVersion : VERSIONS[1],
        capabilities: { tools: {} },
        serverInfo: { name: 'browser-box-person', version: '1' },
        instructions: INSTRUCTIONS,
      });
    case 'ping':
      return ok({});
    case 'tools/list':
      return ok({ tools: TOOLS });
    case 'tools/call':
      if (params.name !== 'hand_to_person') {
        return { jsonrpc: '2.0', id: msg.id, error: { code: -32602, message: `Unknown tool: ${params.name}` } };
      }
      return ok(await handToPerson(params.arguments || {}));
    default:
      return { jsonrpc: '2.0', id: msg.id, error: { code: -32601, message: `Method not found: ${msg.method}` } };
  }
}

async function handleMcp(req, res) {
  if (req.method !== 'POST') return send(res, 405, 'text/plain', 'Method not allowed\n', { Allow: 'POST' });
  let body;
  try { body = JSON.parse(await readBody(req)); } catch {
    return send(res, 400, 'application/json', JSON.stringify({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } }));
  }
  const replies = (await Promise.all((Array.isArray(body) ? body : [body]).map(rpc))).filter(Boolean);
  if (replies.length === 0) { res.writeHead(202); return res.end(); }
  return send(res, 200, 'application/json', JSON.stringify(Array.isArray(body) ? replies : replies[0]));
}

// --- server ------------------------------------------------------------------

const server = http.createServer(async (req, res) => {
  const path = new URL(req.url, 'http://x').pathname;
  try {
    if (path === '/box/agent') return await handleAgent(req, res);
    if (path === '/box/mcp') return await handleMcp(req, res);
    return send(res, 404, 'text/plain', 'Not found\n');
  } catch (e) {
    console.error(`[box-helper] ${req.method} ${path}: ${e.message}`);
    if (!res.headersSent) send(res, 500, 'text/plain', 'Something went wrong; see ./box logs\n');
  }
});

try { fs.unlinkSync(SOCKET); } catch { /* not there */ }
server.listen(SOCKET, () => console.log(`[box-helper] listening on ${SOCKET}`));
for (const sig of ['SIGTERM', 'SIGINT']) process.on(sig, () => server.close(() => process.exit(0)));
