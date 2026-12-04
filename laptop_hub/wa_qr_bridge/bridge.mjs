import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import pino from 'pino';
import QRCode from 'qrcode';
import makeWASocket, {
  Browsers,
  DisconnectReason,
  downloadMediaMessage,
  fetchLatestBaileysVersion,
  jidNormalizedUser,
  useMultiFileAuthState,
} from '@whiskeysockets/baileys';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.WA_BRIDGE_PORT || 8095);
const HUB_URL = (process.env.WA_HUB_URL || 'http://127.0.0.1:8080').replace(/\/+$/, '');
const HUB_TOKEN = (process.env.AGRIMIND_PI_TOKEN || '').trim();
const SESSION_DIR = path.resolve(process.env.WA_SESSION_DIR || path.join(__dirname, '..', 'data', 'wa_session'));

let sock = null;
let state = 'disconnected';
let qrDataUrl = null;
let connectedPhone = null;
let connectedJid = null;
let connectedLid = null;
let lastError = null;
const handledIds = new Set();
const sentMessageIds = new Set();

function rememberInSet(set, id, max = 500) {
  if (!id) return false;
  if (set.has(id)) return true;
  set.add(id);
  if (set.size > max) {
    const first = set.values().next().value;
    set.delete(first);
  }
  return false;
}

function jidToDigits(jid) {
  return String(jid || '').split('@')[0].split(':')[0].replace(/\D/g, '');
}

function buildLidToPhoneMap() {
  const map = {};
  try {
    if (!fs.existsSync(SESSION_DIR)) return map;
    for (const file of fs.readdirSync(SESSION_DIR)) {
      const m = file.match(/^lid-mapping-(\d+)\.json$/);
      if (!m) continue;
      const phone = m[1];
      const val = JSON.parse(fs.readFileSync(path.join(SESSION_DIR, file), 'utf8'));
      if (val) map[String(val).replace(/\D/g, '')] = phone;
    }
  } catch {
    // ignore lid-mapping read failures
  }
  return map;
}

async function fetchWaConfig() {
  if (!HUB_TOKEN) return { allowed: [], replyAllChats: true };
  try {
    const r = await fetch(`${HUB_URL}/api/whatsapp/config`, {
      headers: { Authorization: `Bearer ${HUB_TOKEN}` },
    });
    if (!r.ok) return { allowed: [], replyAllChats: true };
    const d = await r.json();
    const raw = `${d.owner_phone || ''},${d.allowed_phones || ''}`;
    const allowed = raw
      .split(',')
      .map((s) => s.replace(/\D/g, ''))
      .filter((s) => s.length >= 6);
    return {
      allowed,
      replyAllChats: d.reply_all_chats !== false,
    };
  } catch {
    return { allowed: [], replyAllChats: true };
  }
}

async function sendTrackableMessage(jid, content) {
  if (!sock || !jid) return null;
  const sent = await sock.sendMessage(jid, content);
  const id = sent?.key?.id;
  if (id) rememberInSet(sentMessageIds, id);
  return sent;
}

async function runHubCommand(text, sender) {
  const res = await fetch(`${HUB_URL}/api/whatsapp/command`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${HUB_TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ text, sender }),
  });
  return res.json();
}

async function runHubImageAnalysis(imageBuffer, promptText) {
  const res = await fetch(`${HUB_URL}/api/ai/detect-frame`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${HUB_TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      image_base64: imageBuffer.toString('base64'),
      prompt: promptText || 'Inspect leaf health, crop disease, pests, animals, or objects carefully.',
      auto_deter: false,
      language: 'hi',
    }),
  });
  return res.json();
}

async function fetchHubCameraFrame(annotated = true) {
  const route = annotated ? '/api/camera/annotated-frame' : '/api/camera/frame';
  const res = await fetch(`${HUB_URL}${route}`, {
    headers: { Authorization: `Bearer ${HUB_TOKEN}` },
  });
  if (!res.ok) return null;
  const arr = await res.arrayBuffer();
  return Buffer.from(arr);
}

function unwrapMessageContent(msgObj) {
  if (!msgObj) return null;
  if (msgObj.ephemeralMessage?.message) return unwrapMessageContent(msgObj.ephemeralMessage.message);
  if (msgObj.viewOnceMessage?.message) return unwrapMessageContent(msgObj.viewOnceMessage.message);
  if (msgObj.viewOnceMessageV2?.message) return unwrapMessageContent(msgObj.viewOnceMessageV2.message);
  if (msgObj.editedMessage?.message) return unwrapMessageContent(msgObj.editedMessage.message);
  return msgObj;
}

function extractText(content) {
  if (!content) return '';
  return (
    content.conversation ||
    content.extendedTextMessage?.text ||
    content.imageMessage?.caption ||
    content.videoMessage?.caption ||
    ''
  ).trim();
}

async function handleIncomingMessage(msg) {
  if (!msg?.message || !msg?.key?.remoteJid) return;
  const remoteJid = msg.key.remoteJid;
  if (remoteJid === 'status@broadcast' || remoteJid.endsWith('@g.us')) return;

  // Never process echoes of messages sent by the AgriMind bridge itself
  if (msg.key.id && (sentMessageIds.has(msg.key.id) || rememberInSet(handledIds, msg.key.id))) {
    return;
  }

  const content = unwrapMessageContent(msg.message);
  const text = extractText(content);
  const hasImage = Boolean(content?.imageMessage);
  if (!text && !hasImage) return;

  const altJid = msg.key.remoteJidAlt || '';
  const senderDigitsRaw = jidToDigits(remoteJid);
  const altDigits = jidToDigits(altJid);
  const lidMap = buildLidToPhoneMap();
  const mappedPhoneDigits = lidMap[senderDigitsRaw] || '';
  const resolvedDigits = altDigits || mappedPhoneDigits || senderDigitsRaw;

  const myDigits = jidToDigits(connectedJid);
  const myLidDigits = jidToDigits(connectedLid);

  const isSelfChat = Boolean(
    (myDigits && (senderDigitsRaw === myDigits || resolvedDigits === myDigits)) ||
    (myLidDigits && senderDigitsRaw === myLidDigits)
  );

  // If user typed in a third-party chat window from their phone, don't hijack random friend DMs
  if (msg.key.fromMe && !isSelfChat) {
    return;
  }

  const { allowed, replyAllChats } = await fetchWaConfig();
  // Full-number matching (>= 10 digits) so a short suffix cannot impersonate the
  // owner. An empty allowlist trusts nobody except the owner's own self-chat.
  const phonesMatch = (a, b) => {
    if (!a || !b) return false;
    if (a === b) return true;
    const [shorter, longer] = a.length <= b.length ? [a, b] : [b, a];
    return shorter.length >= 10 && longer.endsWith(shorter);
  };
  const isAllowedPhone = allowed.some(
    (a) => phonesMatch(resolvedDigits, a) || phonesMatch(senderDigitsRaw, a)
  );
  const isTrusted = isSelfChat || isAllowedPhone;

  // Commands actuate the pump and deterrents, so they require a trusted sender.
  // reply_all_chats only controls whether strangers get a polite notice.
  if (!isTrusted) {
    if (replyAllChats && sock) {
      await sendTrackableMessage(remoteJid, {
        text: '🔒 *AgriMind:* यह नंबर अधिकृत नहीं है। Farm control के लिए owner से allowlist में जुड़वाएँ।',
      }).catch(() => {});
    }
    return;
  }

  try {
    // Case A: Photo received on WhatsApp (e.g., Leaf health / plant disease / crop / animal photo)
    if (hasImage && sock) {
      const imgBuf = await downloadMediaMessage(msg, 'buffer', {}).catch(() => null);
      if (imgBuf && imgBuf.length > 200) {
        const res = await runHubImageAnalysis(imgBuf, text);
        const dets = Array.isArray(res.detections) && res.detections.length
          ? res.detections.map((d) => `${d.label} (${Math.round((d.confidence || 0) * 100)}%)`).join(', ')
          : 'None';
        const leaf = res.leaf_analysis || {};
        const leafLine = leaf.leaf_detected
          ? `\n🌿 *Leaf Score:* ${leaf.health_score}/100\n${leaf.diagnosis_hi || leaf.diagnosis_en}`
          : '';
        const replyMsg = `📷 *AgriMind AI Photo Report*\n• *Objects:* ${dets}${leafLine}\n\n${res.reading_hi || res.reading_en || ''}`.trim();
        await sendTrackableMessage(remoteJid, { text: replyMsg });
        return;
      }
    }

    const lower = text.toLowerCase();
    const res = await runHubCommand(text, resolvedDigits || remoteJid);
    const replyText = res.reply || 'Done.';
    const wantsPhoto = /\b(photo|pic|camera|scan|capture|khet|leaf|patta|patti|live)\b/i.test(lower);
    if (wantsPhoto && sock) {
      const jpg = await fetchHubCameraFrame(true).catch(() => null);
      if (jpg && jpg.length > 500) {
        await sendTrackableMessage(remoteJid, { image: jpg, caption: replyText });
        return;
      }
    }
    if (sock) {
      await sendTrackableMessage(remoteJid, { text: replyText });
    }
  } catch (err) {
    if (sock) {
      await sendTrackableMessage(remoteJid, { text: `⚠️ *AgriMind Hub Error:* ${err.message}` }).catch(() => {});
    }
  }
}

async function startSocket() {
  if (sock) {
    try { sock.end(); } catch {}
    sock = null;
  }
  fs.mkdirSync(SESSION_DIR, { recursive: true });
  state = 'connecting';
  lastError = null;
  qrDataUrl = null;

  const { state: authState, saveCreds } = await useMultiFileAuthState(SESSION_DIR);
  const { version } = await fetchLatestBaileysVersion().catch(() => ({ version: [2, 3000, 1025190524] }));

  sock = makeWASocket({
    version,
    auth: authState,
    logger: pino({ level: 'silent' }),
    browser: Browsers.ubuntu('AgriMind Hub'),
    printQRInTerminal: false,
    syncFullHistory: false,
  });

  sock.ev.on('creds.update', saveCreds);

  sock.ev.on('connection.update', async (update) => {
    if (update.qr) {
      state = 'qr';
      qrDataUrl = await QRCode.toDataURL(update.qr, { width: 260, margin: 2 }).catch(() => null);
    }
    if (update.connection === 'open') {
      state = 'connected';
      qrDataUrl = null;
      connectedJid = sock.user?.id || null;
      connectedLid = sock.user?.lid || null;
      connectedPhone = connectedJid ? `+${jidToDigits(connectedJid)}` : 'Connected';
      lastError = null;
      console.log('[WA-BRIDGE] Connected:', connectedPhone, 'LID:', connectedLid || 'none');
    }
    if (update.connection === 'close') {
      const code = update.lastDisconnect?.error?.output?.statusCode;
      const loggedOut = code === DisconnectReason.loggedOut;
      state = 'disconnected';
      qrDataUrl = null;
      connectedPhone = null;
      connectedJid = null;
      connectedLid = null;
      lastError = loggedOut ? 'logged_out' : `closed_${code || 'unknown'}`;
      if (loggedOut) {
        fs.rmSync(SESSION_DIR, { recursive: true, force: true });
      } else {
        setTimeout(() => { startSocket().catch(() => {}); }, 4000);
      }
    }
  });

  sock.ev.on('messages.upsert', async ({ messages, type }) => {
    if (type !== 'notify' && type !== 'append') return;
    for (const m of messages || []) {
      await handleIncomingMessage(m);
    }
  });
}

async function disconnectSocket() {
  if (sock) {
    try { await sock.logout(); } catch {}
    try { sock.end(); } catch {}
    sock = null;
  }
  fs.rmSync(SESSION_DIR, { recursive: true, force: true });
  state = 'disconnected';
  qrDataUrl = null;
  connectedPhone = null;
  connectedJid = null;
  connectedLid = null;
}

function readJson(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > 8 * 1024 * 1024) reject(new Error('too_large'));
    });
    req.on('end', () => {
      try { resolve(raw ? JSON.parse(raw) : {}); } catch (e) { reject(e); }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, obj) {
  const buf = Buffer.from(JSON.stringify(obj), 'utf-8');
  res.writeHead(status, { 'Content-Type': 'application/json', 'Content-Length': buf.length });
  res.end(buf);
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'GET' && req.url === '/status') {
      return sendJson(res, 200, {
        available: true,
        state,
        qr_data_url: qrDataUrl,
        phone: connectedPhone,
        error: lastError,
      });
    }
    if (req.method === 'POST' && req.url === '/connect') {
      if (state === 'disconnected') {
        startSocket().catch((e) => { lastError = e.message; state = 'disconnected'; });
      }
      return sendJson(res, 200, { ok: true, state });
    }
    if (req.method === 'POST' && req.url === '/disconnect') {
      await disconnectSocket();
      return sendJson(res, 200, { ok: true, state });
    }
    if (req.method === 'POST' && req.url === '/send') {
      if (state !== 'connected' || !sock) {
        return sendJson(res, 409, { ok: false, error: 'whatsapp_not_connected' });
      }
      const body = await readJson(req);
      const rawPhone = String(body.phone || connectedPhone || '').replace(/\D/g, '');
      const targetJid = body.jid
        ? String(body.jid)
        : (rawPhone ? `${rawPhone}@s.whatsapp.net` : (connectedLid ? jidNormalizedUser(connectedLid) : jidNormalizedUser(connectedJid)));
      if (!targetJid) return sendJson(res, 400, { ok: false, error: 'no_target_jid' });
      if (body.image_base64) {
        const buf = Buffer.from(String(body.image_base64), 'base64');
        await sendTrackableMessage(targetJid, { image: buf, caption: String(body.caption || '') });
      } else {
        await sendTrackableMessage(targetJid, { text: String(body.text || body.caption || '') });
      }
      return sendJson(res, 200, { ok: true, to: targetJid });
    }
    sendJson(res, 404, { error: 'not_found' });
  } catch (err) {
    sendJson(res, 500, { ok: false, error: err.message });
  }
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`[WA-BRIDGE] Listening on http://127.0.0.1:${PORT}`);
  if (fs.existsSync(path.join(SESSION_DIR, 'creds.json'))) {
    startSocket().catch((e) => console.error('[WA-BRIDGE] Resume error:', e.message));
  }
});
