/**
 * 无忧签 WYSign —— UDID 采集 Worker（无第三方依赖）。
 *
 * 流程：
 *   App 生成一次性 token -> GET /p/:token 下载 Profile Service 描述文件
 *   -> iOS 安装时把设备属性 POST 到 /callback?token=...
 *   -> Worker 从 body 提取 UDID 存入 KV（30 分钟）
 *   -> App 轮询 GET /api/poll?token=... 拿到 UDID。
 *
 * KV 绑定名：UDID_KV。只保存 UDID / 机型 / 系统版本与时间，不保存 Apple ID 等任何账号信息。
 */

const TOKEN_TTL = 1800; // 秒，30 分钟
const TOKEN_RE = /^[a-z0-9][a-z0-9-]{7,63}$/i;
const UDID_RE = /[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40}|[0-9A-Fa-f]{24,25}/;

function uuid() {
  if (globalThis.crypto?.randomUUID) return crypto.randomUUID().toUpperCase();
  const b = new Uint8Array(16);
  crypto.getRandomValues(b);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = [...b].map((x) => x.toString(16).padStart(2, "0"));
  return `${h.slice(0, 4).join("")}-${h.slice(4, 6).join("")}-${h
    .slice(6, 8)
    .join("")}-${h.slice(8, 10).join("")}-${h.slice(10, 16).join("")}`.toUpperCase();
}

function xmlEscape(s) {
  return String(s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

function normalizeUDID(raw) {
  if (!raw) return "";
  const u = raw.replace(/[\s-]/g, "").toUpperCase();
  return u.length === 24 || u.length === 25 || u.length === 40 ? u : "";
}

function xmlField(body, key) {
  const re = new RegExp(`<key>${key}</key>\\s*<string>([\\s\\S]*?)</string>`, "i");
  const m = body.match(re);
  if (!m) return "";
  return xmlUnescape(m[1]).trim();
}

function xmlUnescape(s) {
  return s
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)))
    .replace(/&amp;/g, "&");
}

function extractDevice(body) {
  // XML plist 优先按 key 取；binary plist / 其他编码退化为全文正则。
  let udid = normalizeUDID(xmlField(body, "UDID"));
  if (!udid) {
    const m = body.match(UDID_RE);
    if (m) udid = normalizeUDID(m[0]);
  }
  return {
    udid,
    deviceName: xmlField(body, "DEVICE_NAME") || xmlField(body, "DeviceName"),
    product: xmlField(body, "PRODUCT") || xmlField(body, "ProductName"),
    version: xmlField(body, "VERSION") || xmlField(body, "ProductVersion"),
  };
}

function enrollmentProfile(origin, token) {
  // OTA Profile Service：顶层 payload 类型必须是 Profile Service，
  // 且 PayloadContent 是包含 URL / DeviceAttributes 的“字典”（不是数组）。
  // 结构参考 Apple《Over-the-Air Profile Delivery》Profile Service Payload。
  const profileUUID = uuid();
  const callback = `${origin}/callback?token=${encodeURIComponent(token)}`;
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <dict>
    <key>URL</key>
    <string>${xmlEscape(callback)}</string>
    <key>DeviceAttributes</key>
    <array>
      <string>UDID</string>
      <string>DEVICE_NAME</string>
      <string>PRODUCT</string>
      <string>VERSION</string>
      <string>MEID</string>
      <string>SERIAL</string>
    </array>
  </dict>
  <key>PayloadType</key>
  <string>Profile Service</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
  <key>PayloadIdentifier</key>
  <string>com.wysign.udid.enroll</string>
  <key>PayloadUUID</key>
  <string>${profileUUID}</string>
  <key>PayloadDisplayName</key>
  <string>无忧签 · 设备登记</string>
  <key>PayloadDescription</key>
  <string>仅用于读取本机 UDID 以生成描述文件，不包含任何账号或证书信息。</string>
  <key>PayloadOrganization</key>
  <string>WYSign</string>
</dict>
</plist>`;
}

function finishedProfile() {
  const u = uuid();
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array/>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadDisplayName</key>
  <string>无忧签 UDID 登记完成</string>
  <key>PayloadDescription</key>
  <string>UDID 已上报，可返回无忧签；本描述文件可在“设置 - 通用 - VPN与设备管理”中删除。</string>
  <key>PayloadOrganization</key>
  <string>WYSign</string>
  <key>PayloadIdentifier</key>
  <string>com.wysign.udid.done.${u}</string>
  <key>PayloadUUID</key>
  <string>${u}</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>`;
}

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Access-Control-Max-Age": "86400",
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS },
  });
}

function profileResponse(xml) {
  return new Response(xml, {
    headers: {
      "Content-Type": "application/x-apple-aspen-config; charset=utf-8",
      "Content-Disposition": 'attachment; filename="wysign-udid.mobileconfig"',
      "Cache-Control": "no-store",
      ...CORS,
    },
  });
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS });
    }

    const url = new URL(request.url);
    const kv = env.UDID_KV;

    try {
      // 健康检查
      if (url.pathname === "/" || url.pathname === "/health") {
        return new Response("WYSign UDID worker ok. Use /p/<token> from the app.", {
          headers: { "Content-Type": "text/plain; charset=utf-8", ...CORS },
        });
      }

      // App 主动创建会话（token 也可由 App 本地生成，此接口仅为方便）
      if (url.pathname === "/api/start" && (request.method === "GET" || request.method === "POST")) {
        if (!kv) return json({ error: "KV binding UDID_KV missing" }, 500);
        const token = uuid().toLowerCase();
        await kv.put(`udid:${token}`, JSON.stringify({ status: "pending" }), {
          expirationTtl: TOKEN_TTL,
        });
        return json({ token, installURL: `/p/${token}`, ttl: TOKEN_TTL });
      }

      // 下载描述文件
      let m = url.pathname.match(/^\/p\/([A-Za-z0-9-]+)\/?$/);
      if (m && request.method === "GET") {
        const token = m[1];
        if (!TOKEN_RE.test(token)) return new Response("bad token", { status: 400 });
        return profileResponse(enrollmentProfile(url.origin, token));
      }

      // iOS 安装时回调上报设备属性
      m = url.pathname.match(/^\/callback\/?$/);
      if (m && request.method === "POST") {
        const token = url.searchParams.get("token") || "";
        if (!TOKEN_RE.test(token)) return new Response("bad token", { status: 400 });
        const body = await request.text();
        const device = extractDevice(body);
        // 诊断日志不打印 UDID 明文，只记录是否解析成功与 body 长度。
        console.log(
          `udid callback token=${token.slice(0, 8)} bytes=${body.length} parsed=${device.udid ? "yes" : "no"}`
        );
        if (!device.udid) {
          // 解析失败也记录一个不含设备标识的状态，便于区分“没回调”和“回调无法解析”。
          if (kv) {
            await kv.put(
              `udid:${token}`,
              JSON.stringify({ status: "parse_failed", at: Date.now(), bytes: body.length }),
              { expirationTtl: TOKEN_TTL }
            );
          }
          // 即使解析失败也返回收尾 profile，避免 iOS 停在报错页。
          return profileResponse(finishedProfile());
        }
        if (kv) {
          await kv.put(
            `udid:${token}`,
            JSON.stringify({ status: "ready", ...device, at: Date.now() }),
            { expirationTtl: TOKEN_TTL }
          );
        }
        return profileResponse(finishedProfile());
      }

      // App 轮询
      if (url.pathname === "/api/poll" && request.method === "GET") {
        if (!kv) return json({ error: "KV binding UDID_KV missing" }, 500);
        const token = url.searchParams.get("token") || "";
        if (!TOKEN_RE.test(token)) return json({ status: "invalid_token" }, 400);
        const raw = await kv.get(`udid:${token}`);
        if (!raw) return json({ status: "expired" }, 404);
        const data = JSON.parse(raw);
        if (data.status !== "ready") return json({ status: "pending" });
        return json({
          status: "ready",
          udid: data.udid,
          deviceName: data.deviceName || "",
          product: data.product || "",
          version: data.version || "",
          at: data.at || 0,
        });
      }

      return json({ error: "not_found" }, 404);
    } catch (e) {
      return json({ error: "worker_error", detail: String(e?.message || e) }, 500);
    }
  },
};
