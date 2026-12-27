# WYSign UDID 采集 Worker

Apple ID 免费自签需要先拿到目标设备 UDID。iOS 不允许普通 App 直接读取 UDID，
本服务通过一次性 **OTA Profile Service 描述文件回调** 采集：

```
无忧签 App                Cloudflare Worker + KV              iOS 安装器
   │ 生成 token ───────────► /p/<token> 描述文件 ──────────────►│
   │                          ◄──── POST /callback（含 UDID）─│ 安装时上报
   │ 轮询 /api/poll ────────► KV（30 分钟）                    │
   │◄──── UDID / 机型 ────────│                                 │
```

只保存 UDID、机型、系统版本与上报时间，**不保存 Apple ID、密码、证书**。

---

## 方式一：Wrangler 命令行部署（推荐）

需要 Node.js 18+ 与一个 Cloudflare 账号。

```bash
cd deploy/udid-worker
npm install -g wrangler
wrangler login

# 1. 创建 KV，记下输出的 id
wrangler kv namespace create UDID_KV

# 2. 把 wrangler.toml 里的 REPLACE_WITH_YOUR_KV_NAMESPACE_ID 改成上一步的 id

# 3. 部署
wrangler deploy
```

部署成功后会得到：

```
https://wysign-udid.<你的子域>.workers.dev
```

把这个地址填进无忧签 App：**设置 → 本机 UDID → 采集服务地址**。

> 若要绑定自己的域名（例如 `udid.example.com`），在 Cloudflare 控制台
> Workers & Pages → 本服务 → Settings → Domains & Routes 添加即可。
> 描述文件回调必须是 **HTTPS** 地址。

---

## 方式二：Cloudflare 控制台粘贴（不装命令行）

1. Cloudflare 控制台 → **Workers & Pages** → **Create** → **Create Worker**，
   名字例如 `wysign-udid`，部署一个默认 Hello World。
2. 进入 Worker → **Edit code**，把 `worker.js` 全部内容粘贴覆盖并 Deploy。
3. **Settings → Bindings → KV Namespaces** 添加绑定：
   - Variable name：`UDID_KV`
   - KV namespace：新建一个（例如 `wysign_udid`）。
4. 回到 Worker 详情页拿到 `https://....workers.dev` 地址。

---

## 接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/`、`/health` | 健康检查 |
| GET/POST | `/api/start` | 创建一次性会话，返回 `token` 与 `installURL`（App 也可本地生成 token） |
| GET | `/p/<token>` | 下载 `wysign-udid.mobileconfig`（Profile Service） |
| POST | `/callback?token=<token>` | iOS 安装描述文件时回调，解析并写入 KV |
| GET | `/api/poll?token=<token>` | App 轮询：`pending` / `ready` / `expired` |

KV key 为 `udid:<token>`，TTL 1800 秒。

---

## 手机端操作

1. 打开无忧签 **设置 → 本机 UDID**，填入 Worker 地址。
2. 点 **获取本机 UDID**，自动跳到 Safari 下载描述文件。
3. 到 **设置 → 通用 → VPN与设备管理** 安装「无忧签 · 设备登记」。
   - 描述文件未经过苹果签名，会有红色/未验证提示，属正常现象。
   - 它只向你自己的 Worker 上报 UDID 等设备属性。
4. 安装完成后回到无忧签，页面会自动显示 UDID；也可点 **我已安装，立即查询**。
5. 采集完成后，可在系统设置里删除该描述文件。

### 常见情况

- **安装末尾提示描述文件错误/无法安装**：UDID 在安装发起回调时通常已经写入 KV，
  回 App 点「立即查询」即可；随后删除残留描述文件。
- **一直 pending**：确认手机网络能打开 Worker 域名（蜂窝/Wi‑Fi 均可）；
  企业网络/代理可能拦截描述文件安装，可换网络重试。
- **会话过期**：token 30 分钟有效，重新点一次获取即可。

---

## 安全注意

- Worker 不要求登录即可用 `/p` 与 `/callback`，但 token 为一次性随机值且 30 分钟过期；
  KV 中不长期留存设备标识。如需更强控制，可在 `worker.js` 增加 App 预置密钥校验。
- 不要把 Apple ID 密码、2FA 验证码、p12 私钥发送到本 Worker；M2 的账号鉴权与
  M3 的证书申请均在 App 端与 Apple 官方接口之间完成。
