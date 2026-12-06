const PAIRING_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
const PAIRING_TTL_SECONDS = 86400;
const KEY_PREFIX = "cast:";

const memoryRoomStore = new Map();

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Cache-Control": "no-store, no-cache, must-revalidate",
  "Content-Type": "application/json; charset=utf-8",
};

export function normalizePairingCode(raw) {
  const cleaned = String(raw || "")
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, "");
  if (cleaned.length < 4 || cleaned.length > 8) return null;
  return cleaned;
}

export function generatePairingCode(length = 6) {
  let out = "";
  const buf = new Uint8Array(length);
  if (typeof globalThis.crypto?.getRandomValues === "function") {
    globalThis.crypto.getRandomValues(buf);
    for (let i = 0; i < length; i++) {
      out += PAIRING_ALPHABET[buf[i] % PAIRING_ALPHABET.length];
    }
    return out;
  }
  for (let i = 0; i < length; i++) {
    out += PAIRING_ALPHABET[Math.floor(Math.random() * PAIRING_ALPHABET.length)];
  }
  return out;
}

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: CORS_HEADERS,
  });
}

function getStorageAdapter(env) {
  const kv = env?.DTV_CAST_KV;
  if (kv && typeof kv.get === "function" && typeof kv.put === "function") {
    return {
      async get(code) {
        const raw = await kv.get(`${KEY_PREFIX}${code}`);
        if (!raw) return null;
        try {
          return JSON.parse(raw);
        } catch {
          return null;
        }
      },
      async put(code, value) {
        await kv.put(`${KEY_PREFIX}${code}`, JSON.stringify(value), {
          expirationTtl: PAIRING_TTL_SECONDS,
        });
      },
    };
  }
  return {
    async get(code) {
      const entry = memoryRoomStore.get(code);
      if (!entry) return null;
      if (entry.expiresAt <= Date.now()) {
        memoryRoomStore.delete(code);
        return null;
      }
      return entry.value;
    },
    async put(code, value) {
      memoryRoomStore.set(code, {
        value,
        expiresAt: Date.now() + PAIRING_TTL_SECONDS * 1000,
      });
    },
  };
}

export function clearMemoryCastStoreForTest() {
  memoryRoomStore.clear();
}

function normalizeIncomingPayload(body) {
  const candidate =
    body && typeof body.payload === "object" && body.payload !== null
      ? body.payload
      : body;
  if (!candidate || typeof candidate !== "object") return null;

  const type = String(candidate.type || "").trim().toLowerCase();
  if (type === "control") {
    const command = String(candidate.command || "").trim();
    if (!command) return null;
    const deltaSec = Number(candidate.deltaSec || 0) || 0;
    return {
      type: "control",
      source: "control",
      id: command,
      command,
      deltaSec,
    };
  }

  const source = String(candidate.source || "").trim().toLowerCase();
  const id = String(candidate.id || "").trim();
  const link = String(candidate.link || candidate.url || "").trim();
  const title = String(candidate.title || "").trim();
  if (!source && !link) return null;
  if (source && !id && !link) return null;
  return {
    source: source || "link",
    id: id || link,
    title,
    detailUrl: String(candidate.detailUrl || "").trim(),
    posterUrl: String(candidate.posterUrl || "").trim(),
    showId: String(candidate.showId || "").trim(),
    partIndex: Math.max(0, Number(candidate.partIndex || 0) || 0),
    groupIdx: Math.max(0, Number(candidate.groupIdx || 0) || 0),
    epIdx: Math.max(0, Number(candidate.epIdx || 0) || 0),
    line: String(candidate.line || "").trim(),
    url: link,
  };
}

export async function onRequest(context) {
  const { request, env } = context;
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  const store = getStorageAdapter(env);
  const url = new URL(request.url);

  if (request.method === "GET") {
    const code = normalizePairingCode(url.searchParams.get("code"));
    if (!code) {
      return jsonResponse({ ok: false, error: "無效的電視配對碼" }, 400);
    }
    const after = Math.max(0, Number(url.searchParams.get("after") || 0) || 0);
    const room = await store.get(code);
    const pending = room?.pending || null;
    const item = pending && Number(pending.seq || 0) > after ? pending : null;
    return jsonResponse({ ok: true, code, item });
  }

  if (request.method === "POST") {
    let body = null;
    try {
      body = await request.json();
    } catch {
      return jsonResponse({ ok: false, error: "請提供有效的 JSON 內容" }, 400);
    }

    const action = String(body?.action || "send").trim().toLowerCase();

    if (action === "register") {
      const requestedCode = normalizePairingCode(body?.code);
      const code = requestedCode || generatePairingCode(6);
      const existing = await store.get(code);
      await store.put(code, {
        code,
        updatedAt: Date.now(),
        pending: existing?.pending || null,
      });
      return jsonResponse({ ok: true, code });
    }

    const code = normalizePairingCode(body?.code);
    if (!code) {
      return jsonResponse({ ok: false, error: "請輸入 4 至 8 位電視配對碼" }, 400);
    }

    if (action === "ack") {
      const ackSeq = Number(body?.seq || 0) || 0;
      const existing = await store.get(code);
      if (existing && existing.pending && Number(existing.pending.seq || 0) <= ackSeq) {
        await store.put(code, {
          ...existing,
          updatedAt: Date.now(),
          pending: null,
        });
      }
      return jsonResponse({ ok: true, code });
    }

    const payload = normalizeIncomingPayload(body);
    if (!payload) {
      return jsonResponse({ ok: false, error: "缺少影片識別資訊" }, 400);
    }

    const existing = await store.get(code);
    const now = Date.now();
    const prevSeq = Number(existing?.pending?.seq || 0) || 0;
    const nextSeq = Math.max(now, prevSeq + 1);
    const pending = {
      ...payload,
      seq: nextSeq,
      pushedAt: now,
    };
    await store.put(code, {
      code,
      updatedAt: now,
      pending,
    });

    return jsonResponse({ ok: true, code, seq: nextSeq });
  }

  return jsonResponse({ ok: false, error: "Method Not Allowed" }, 405);
}
