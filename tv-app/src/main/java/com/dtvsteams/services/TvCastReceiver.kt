package com.dtvsteams.services

import android.os.Build
import com.dtvsteams.catalog.CatalogEpisode
import com.dtvsteams.catalog.CatalogPart
import com.dtvsteams.catalog.Parser
import com.dtvsteams.catalog.ShowChannels
import com.dtvsteams.duboku.DubokuService
import com.dtvsteams.girigiri.GirigiriService
import com.dtvsteams.huarenok.HuarenokService
import com.dtvsteams.kazumi.KazumiService
import com.dtvsteams.kkys20.Kkys20Service
import com.dtvsteams.kubb.KubbService
import com.dtvsteams.nunuyy.NunuyyService
import com.dtvsteams.ui.UnifiedVodCard
import com.dtvsteams.xiaobao.XiaobaoService
import com.dtvsteams.xifanacg.XifanacgService
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.net.URLDecoder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

data class TvCastPayload(
    val source: GlobalSearchSourceId,
    val id: String,
    val title: String = "",
    val detailUrl: String = "",
    val posterUrl: String = "",
    val showId: String = "",
    val partIndex: Int = 0,
    val url: String = ""
) {
    fun toVodCard(): UnifiedVodCard = UnifiedVodCard(
        id = id,
        title = title.ifEmpty { id },
        detailUrl = detailUrl,
        posterUrl = posterUrl
    )

    fun toCatalogEpisode(): CatalogEpisode {
        val targetUrl = url.ifEmpty { detailUrl.ifEmpty { id } }
        val resolvedShowId = showId.ifEmpty {
            Parser.detectShowId("$title $targetUrl").ifEmpty { ShowChannels.defaultChannel.id }
        }
        val ch = ShowChannels.findById(resolvedShowId)
        val cachedMatch = ch.fallbackEpisodes.firstOrNull { it.id == id || it.url == targetUrl }
        if (cachedMatch != null) return cachedMatch

        val partCount = maxOf(1, partIndex + 1)
        val parts = (0 until partCount).map { i ->
            val pUrl = if (i == 0) targetUrl else "${targetUrl.trimEnd('/')}/${i + 1}/"
            CatalogPart(label = "Part ${i + 1}", url = pUrl)
        }
        val parsedDate = Regex("""\d{4}-\d{2}-\d{2}""").find(title)?.value.orEmpty()
        return CatalogEpisode(
            id = id.ifEmpty { targetUrl },
            title = title.ifEmpty { "${ch.name} 推播節目" },
            date = parsedDate,
            url = targetUrl,
            showId = ch.id,
            showName = ch.name,
            poster = posterUrl,
            parts = parts
        )
    }
}

object TvCastParser {
    private val PORTAL_DETAIL_ROUTE = Regex("""^/([a-z0-9]+)/v/([^/?#]+)""")
    private val TV_WATCH_ROUTE = Regex("""^/shows/([^/]+)/watch""")

    private fun parseQueryParams(rawQuery: String?): Map<String, String> {
        if (rawQuery.isNullOrBlank()) return emptyMap()
        val out = linkedMapOf<String, String>()
        for (pair in rawQuery.split('&')) {
            if (pair.isEmpty()) continue
            val eq = pair.indexOf('=')
            val key = if (eq >= 0) pair.substring(0, eq) else pair
            val valRaw = if (eq >= 0) pair.substring(eq + 1) else ""
            val decodedKey = runCatching { URLDecoder.decode(key, "UTF-8") }.getOrDefault(key)
            val decodedVal = runCatching { URLDecoder.decode(valRaw, "UTF-8") }.getOrDefault(valRaw)
            if (decodedKey.isNotEmpty()) {
                out[decodedKey] = decodedVal
            }
        }
        return out
    }

    private fun sourceFromId(raw: String): GlobalSearchSourceId? {
        val clean = raw.trim().lowercase()
        return GlobalSearchSourceId.entries.firstOrNull { it.id == clean }
            ?: when (clean) {
                "dbku" -> GlobalSearchSourceId.DUBOKU
                else -> null
            }
    }

    fun parseCastLink(rawInput: String, titleOverride: String = ""): TvCastPayload? {
        val raw = rawInput.trim()
        if (raw.isEmpty()) return null
        val uri = runCatching { URI(raw) }.getOrNull() ?: return null
        val path = uri.rawPath.orEmpty()
        val query = parseQueryParams(uri.rawQuery)
        val partIndex = (query["part"]?.toIntOrNull()?.minus(1) ?: 0).coerceAtLeast(0)

        // 1. Canonical Web route: /<portal>/v/<id>
        PORTAL_DETAIL_ROUTE.find(path)?.let { match ->
            val source = sourceFromId(match.groupValues[1])
            val id = runCatching { URLDecoder.decode(match.groupValues[2], "UTF-8") }
                .getOrDefault(match.groupValues[2])
            if (source != null && source != GlobalSearchSourceId.TV && id.isNotEmpty()) {
                return TvCastPayload(
                    source = source,
                    id = id,
                    title = titleOverride.ifEmpty { "${source.label} ($id)" }
                )
            }
        }

        // 2. Canonical TV watch route: /shows/<channelId>/watch?ep=...&part=...
        TV_WATCH_ROUTE.find(path)?.let { match ->
            val showId = runCatching { URLDecoder.decode(match.groupValues[1], "UTF-8") }
                .getOrDefault(match.groupValues[1])
            val ep = query["ep"].orEmpty().trim()
            if (ep.isNotEmpty()) {
                return TvCastPayload(
                    source = GlobalSearchSourceId.TV,
                    id = ep,
                    title = titleOverride,
                    showId = showId,
                    partIndex = partIndex,
                    url = ep
                )
            }
        }

        // 3. Legacy / ShareDialog URL: https://dtvsteams.pages.dev/?ep=...&part=...
        val epParam = query["ep"].orEmpty().trim()
        if (epParam.isNotEmpty()) {
            return TvCastPayload(
                source = GlobalSearchSourceId.TV,
                id = epParam,
                title = titleOverride,
                showId = query["show"].orEmpty().ifEmpty { Parser.detectShowId(epParam) },
                partIndex = partIndex,
                url = epParam
            )
        }

        // 4. Direct portal / variety show URLs
        val lower = raw.lowercase()
        return when {
            lower.contains("dbku.tv") || lower.contains("dbkk.cc") -> {
                val id = DubokuService.extractVodId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.DUBOKU, id, titleOverride.ifEmpty { "獨播庫 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("kubb.tv") -> {
                val key = KubbService.extractVodKey(raw)
                if (key.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.KUBB, key, titleOverride.ifEmpty { "酷播 ($key)" }) else null
            }
            XiaobaoService.isPortalUrl(raw) -> {
                val id = XiaobaoService.extractVodId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.XIAOBAO, id, titleOverride.ifEmpty { "小寶影院 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("nunuyy") -> {
                val id = NunuyyService.extractVodId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.NUNUYY, id, titleOverride.ifEmpty { "努努影院 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("huarenok") || lower.contains("huavod") -> {
                val id = HuarenokService.extractVodId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.HUARENOK, id, titleOverride.ifEmpty { "華人影院 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("kkys20") || lower.contains("kekys") -> {
                val id = Kkys20Service.extractVodId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.KKYS20, id, titleOverride.ifEmpty { "可可影視 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("girigiri") -> {
                val id = GirigiriService.extractVodId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.GIRIGIRI, id, titleOverride.ifEmpty { "GiriGiri愛 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("bgm.tv") || lower.contains("bangumi.tv") -> {
                val id = KazumiService.extractSubjectId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.KAZUMI, id, titleOverride.ifEmpty { "Kazumi ($id)" }, detailUrl = raw) else null
            }
            lower.contains("xifanacg") -> {
                val id = XifanacgService.extractAnimeId(raw)
                if (id.isNotEmpty()) TvCastPayload(GlobalSearchSourceId.XIFANACG, id, titleOverride.ifEmpty { "稀飯動漫 ($id)" }, detailUrl = raw) else null
            }
            lower.contains("srgoideas.com") -> {
                TvCastPayload(
                    source = GlobalSearchSourceId.TV,
                    id = raw,
                    title = titleOverride,
                    showId = Parser.detectShowId(raw),
                    partIndex = partIndex,
                    url = raw
                )
            }
            else -> null
        }
    }

    fun parseCastJson(rawJson: String): TvCastPayload? {
        val obj = runCatching { JSONObject(rawJson) }.getOrNull() ?: return null
        val link = obj.optString("link").trim()
        val title = obj.optString("title").trim()
        if (link.isNotEmpty()) {
            return parseCastLink(link, titleOverride = title)
        }
        val sourceRaw = obj.optString("source").trim()
        val source = sourceFromId(sourceRaw) ?: return null
        val id = obj.optString("id").trim()
        val url = obj.optString("url").trim()
        val detailUrl = obj.optString("detailUrl").trim()
        val effectiveId = id.ifEmpty { url.ifEmpty { detailUrl } }
        if (effectiveId.isEmpty()) return null
        return TvCastPayload(
            source = source,
            id = effectiveId,
            title = title,
            detailUrl = detailUrl,
            posterUrl = obj.optString("posterUrl").trim(),
            showId = obj.optString("showId").trim(),
            partIndex = obj.optInt("partIndex", 0).coerceAtLeast(0),
            url = url
        )
    }
}

data class TvCastControlCommand(
    val command: String,
    val deltaSec: Int = 0
)

class TvCastReceiver(
    private val deviceNameProvider: () -> String = { defaultDeviceName() },
    private val onCastReceived: (TvCastPayload) -> Unit,
    private val onControlReceived: ((TvCastControlCommand) -> Unit)? = null
) {
    companion object {
        const val DEFAULT_HTTP_PORT = 8788
        const val DEFAULT_DISCOVERY_PORT = 8789
        const val DISCOVERY_MAGIC = "DTVSTEAMS_DISCOVER"

        fun defaultDeviceName(): String {
            val model = Build.MODEL?.trim().orEmpty()
            return if (model.isNotEmpty()) "dTVSteams TV ($model)" else "dTVSteams TV"
        }

        fun getLocalIpv4Address(): String? {
            return runCatching {
                val candidates = mutableListOf<Pair<Int, String>>()
                val ifaces = NetworkInterface.getNetworkInterfaces() ?: return@runCatching null
                while (ifaces.hasMoreElements()) {
                    val iface = ifaces.nextElement()
                    if (!iface.isUp || iface.isLoopback) continue
                    val name = iface.name.lowercase()
                    val addrs = iface.inetAddresses
                    while (addrs.hasMoreElements()) {
                        val addr = addrs.nextElement()
                        if (addr is Inet4Address && !addr.isLoopbackAddress) {
                            val ip = addr.hostAddress ?: continue
                            val priority = when {
                                name.startsWith("eth") || name.startsWith("wlan") -> 0
                                ip.startsWith("192.168.") || ip.startsWith("10.") -> 1
                                else -> 2
                            }
                            candidates += priority to ip
                        }
                    }
                }
                candidates.minByOrNull { it.first }?.second
            }.getOrNull()
        }
    }

    private val running = AtomicBoolean(false)
    private var httpSocket: ServerSocket? = null
    private var udpSocket: DatagramSocket? = null
    private val executor = Executors.newCachedThreadPool()

    var port: Int = DEFAULT_HTTP_PORT
        private set

    val isRunning: Boolean
        get() = running.get()

    fun receiverUrl(): String? {
        val ip = getLocalIpv4Address() ?: return null
        return "http://$ip:$port"
    }

    fun start(
        preferredHttpPort: Int = DEFAULT_HTTP_PORT,
        discoveryPort: Int = DEFAULT_DISCOVERY_PORT
    ) {
        if (!running.compareAndSet(false, true)) return

        val server = runCatching { ServerSocket(preferredHttpPort) }.getOrElse {
            runCatching { ServerSocket(0) }.getOrNull()
        }
        if (server == null) {
            running.set(false)
            return
        }
        httpSocket = server
        port = server.localPort

        executor.execute { acceptHttpLoop(server) }

        val udp = runCatching {
            DatagramSocket(discoveryPort, InetAddress.getByName("0.0.0.0")).apply {
                broadcast = true
            }
        }.getOrNull()
        if (udp != null) {
            udpSocket = udp
            executor.execute { acceptUdpLoop(udp) }
        }
    }

    fun stop() {
        if (!running.compareAndSet(true, false)) return
        runCatching { httpSocket?.close() }
        runCatching { udpSocket?.close() }
        httpSocket = null
        udpSocket = null
    }

    private fun acceptHttpLoop(server: ServerSocket) {
        while (running.get() && !server.isClosed) {
            val client = runCatching { server.accept() }.getOrNull() ?: break
            executor.execute { handleClient(client) }
        }
    }

    private fun acceptUdpLoop(socket: DatagramSocket) {
        val buf = ByteArray(512)
        while (running.get() && !socket.isClosed) {
            val packet = DatagramPacket(buf, buf.size)
            val ok = runCatching { socket.receive(packet) }.isSuccess
            if (!ok) break
            val msg = String(packet.data, 0, packet.length, Charsets.UTF_8).trim()
            if (msg.contains(DISCOVERY_MAGIC)) {
                val reply = JSONObject().apply {
                    put("ok", true)
                    put("app", "dtvsteams-tv")
                    put("name", deviceNameProvider())
                    put("port", port)
                    getLocalIpv4Address()?.let { put("ip", it) }
                }.toString().toByteArray(Charsets.UTF_8)
                runCatching {
                    socket.send(DatagramPacket(reply, reply.size, packet.address, packet.port))
                }
            }
        }
    }

    private fun handleClient(socket: Socket) {
        socket.use { s ->
            s.soTimeout = 5000
            val input = BufferedInputStream(s.getInputStream())
            val headerBytes = ByteArrayOutputStream()
            var prev = -1
            var matched = 0
            while (headerBytes.size() < 32 * 1024) {
                val b = input.read()
                if (b == -1) break
                headerBytes.write(b)
                if ((matched == 0 && b == '\r'.code) ||
                    (matched == 1 && b == '\n'.code) ||
                    (matched == 2 && b == '\r'.code) ||
                    (matched == 3 && b == '\n'.code)
                ) {
                    matched++
                    if (matched == 4) break
                } else if (prev == '\n'.code && b == '\n'.code) {
                    break
                } else {
                    matched = if (b == '\r'.code) 1 else 0
                }
                prev = b
            }

            val headerText = headerBytes.toString(Charsets.UTF_8.name())
            val lines = headerText.split("\r\n", "\n")
            val reqLine = lines.firstOrNull()?.trim().orEmpty()
            val parts = reqLine.split(' ')
            if (parts.size < 2) return
            val method = parts[0].uppercase()
            val rawTarget = parts[1]
            val path = rawTarget.substringBefore('?')

            var contentLength = 0
            for (line in lines.drop(1)) {
                val idx = line.indexOf(':')
                if (idx > 0 && line.substring(0, idx).trim().equals("Content-Length", ignoreCase = true)) {
                    contentLength = line.substring(idx + 1).trim().toIntOrNull()?.coerceIn(0, 64 * 1024) ?: 0
                }
            }

            val bodyBytes = ByteArray(contentLength)
            var readSoFar = 0
            while (readSoFar < contentLength) {
                val n = input.read(bodyBytes, readSoFar, contentLength - readSoFar)
                if (n <= 0) break
                readSoFar += n
            }
            val body = String(bodyBytes, 0, readSoFar, Charsets.UTF_8)

            when {
                method == "OPTIONS" -> sendResponse(s, 204, "text/plain; charset=utf-8", "")
                method == "GET" && path == "/ping" -> {
                    val json = JSONObject().apply {
                        put("ok", true)
                        put("app", "dtvsteams-tv")
                        put("name", deviceNameProvider())
                        put("port", port)
                    }.toString()
                    sendResponse(s, 200, "application/json; charset=utf-8", json)
                }
                method == "GET" && (path == "/" || path == "/index.html") -> {
                    sendResponse(s, 200, "text/html; charset=utf-8", buildReceiverHtmlPage(deviceNameProvider()))
                }
                method == "POST" && path == "/cast" -> {
                    val obj = runCatching { JSONObject(body) }.getOrNull()
                    if (obj != null && obj.optString("type") == "control") {
                        val command = obj.optString("command").trim()
                        val deltaSec = obj.optInt("deltaSec", 0)
                        if (command.isNotEmpty()) {
                            onControlReceived?.invoke(TvCastControlCommand(command, deltaSec))
                            val ctrlResp = JSONObject().apply {
                                put("ok", true)
                                put("type", "control")
                                put("command", command)
                            }.toString()
                            sendResponse(s, 200, "application/json; charset=utf-8", ctrlResp)
                        } else {
                            sendResponse(s, 400, "application/json; charset=utf-8", """{"ok":false,"error":"缺少控制指令"}""")
                        }
                    } else {
                        val payload = TvCastParser.parseCastJson(body)
                        if (payload == null) {
                            sendResponse(s, 400, "application/json; charset=utf-8", """{"ok":false,"error":"無效的影片連結或資料格式"}""")
                        } else {
                            onCastReceived(payload)
                            val resp = JSONObject().apply {
                                put("ok", true)
                                put("source", payload.source.id)
                                put("id", payload.id)
                                put("title", payload.title)
                            }.toString()
                            sendResponse(s, 200, "application/json; charset=utf-8", resp)
                        }
                    }
                }
                else -> sendResponse(s, 404, "application/json; charset=utf-8", """{"ok":false,"error":"Not found"}""")
            }
        }
    }

    private fun sendResponse(socket: Socket, status: Int, contentType: String, body: String) {
        val statusText = when (status) {
            200 -> "OK"
            204 -> "No Content"
            400 -> "Bad Request"
            else -> "Not Found"
        }
        val bodyBytes = body.toByteArray(Charsets.UTF_8)
        val headers = buildString {
            append("HTTP/1.1 $status $statusText\r\n")
            append("Content-Type: $contentType\r\n")
            append("Content-Length: ${bodyBytes.size}\r\n")
            append("Access-Control-Allow-Origin: *\r\n")
            append("Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n")
            append("Access-Control-Allow-Headers: Content-Type\r\n")
            append("Connection: close\r\n\r\n")
        }.toByteArray(Charsets.UTF_8)
        val out = socket.getOutputStream()
        out.write(headers)
        if (bodyBytes.isNotEmpty()) out.write(bodyBytes)
        out.flush()
    }

    private fun buildReceiverHtmlPage(deviceName: String): String {
        val safeName = deviceName
            .replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
        return """<!doctype html>
<html lang="zh-Hant">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>傳送到電視 · $safeName</title>
  <style>
    :root { color-scheme: dark; }
    body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #0f1115; color: #f4f4f5; padding: 20px; }
    .card { max-width: 520px; margin: 24px auto; background: #181b22; border: 1px solid #2b303c; border-radius: 20px; padding: 20px; box-shadow: 0 12px 32px rgba(0,0,0,.45); }
    h1 { margin: 0 0 6px; font-size: 20px; }
    .sub { margin: 0 0 16px; color: #a1a1aa; font-size: 13px; line-height: 1.5; }
    .badge { display: inline-block; background: rgba(34,197,94,.16); color: #4ade80; border: 1px solid rgba(34,197,94,.35); border-radius: 999px; padding: 3px 10px; font-size: 12px; font-weight: 600; margin-bottom: 12px; }
    textarea { width: 100%; box-sizing: border-box; min-height: 88px; border-radius: 12px; border: 1px solid #323846; background: #101218; color: #f4f4f5; padding: 12px; font-size: 14px; resize: vertical; }
    .row { display: flex; gap: 10px; margin-top: 12px; }
    button { flex: 1; border: 0; border-radius: 12px; padding: 12px 16px; font-size: 15px; font-weight: 700; cursor: pointer; background: #e50914; color: #fff; }
    button.sec { flex: 0 0 auto; background: #262b36; color: #e4e4e7; font-weight: 600; }
    .msg { margin-top: 12px; font-size: 13px; line-height: 1.5; color: #a1a1aa; }
    .ok { color: #4ade80; }
    .err { color: #f87171; }
  </style>
</head>
<body>
  <div class="card">
    <div class="badge">● 已連線：$safeName</div>
    <h1>📺 傳送到電視開播</h1>
    <p class="sub">貼上在手機網頁版（dtvsteams.pages.dev）或片源網站複製的劇集／電影／動漫連結，即可直接在電視端開啟。</p>
    <textarea id="link" placeholder="https://dtvsteams.pages.dev/duboku/v/12345"></textarea>
    <div class="row">
      <button id="sendBtn" type="button">🚀 傳送到電視</button>
      <button id="clearBtn" class="sec" type="button">清除</button>
    </div>
    <div id="status" class="msg"></div>
  </div>
  <script>
    const input = document.getElementById('link');
    const statusEl = document.getElementById('status');
    const sendBtn = document.getElementById('sendBtn');
    const clearBtn = document.getElementById('clearBtn');
    const params = new URLSearchParams(location.search);
    const prefill = params.get('link') || '';
    const preTitle = params.get('title') || '';
    if (prefill) input.value = prefill;
    async function sendCast() {
      const link = input.value.trim();
      if (!link) {
        statusEl.className = 'msg err';
        statusEl.textContent = '請先貼上劇集或電影連結';
        return;
      }
      sendBtn.disabled = true;
      statusEl.className = 'msg';
      statusEl.textContent = '正在傳送至電視...';
      try {
        const res = await fetch('/cast', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ link, title: preTitle })
        });
        const data = await res.json();
        if (res.ok && data.ok) {
          statusEl.className = 'msg ok';
          statusEl.textContent = '✅ 已成功傳送到電視：' + (data.title || data.id);
        } else {
          statusEl.className = 'msg err';
          statusEl.textContent = '❌ ' + (data.error || '無法辨識此連結格式');
        }
      } catch (e) {
        statusEl.className = 'msg err';
        statusEl.textContent = '❌ 無法連線至電視：' + e;
      } finally {
        sendBtn.disabled = false;
      }
    }
    sendBtn.addEventListener('click', sendCast);
    clearBtn.addEventListener('click', () => { input.value = ''; statusEl.textContent = ''; });
    if (prefill && params.get('autoplay') === '1') {
      sendCast();
    }
  </script>
</body>
</html>"""
    }
}
