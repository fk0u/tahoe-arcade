package tech.kousozo.tahoetv.core

import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.nio.charset.StandardCharsets
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONArray
import org.json.JSONObject

/**
 * Lightweight embedded HTTP + SSE relay server for Tahoe Arcade.
 *
 * Serves the HTML5 Arcade Display (`/`) for the built-in WebView on TV/Smartboard/Tablet/Desktop
 * and the Phone Companion Controller & Motion Camera (`/c`) for any phone browser on the same Wi-Fi.
 * Pure stdlib `ServerSocket` so it works identically on Android and Desktop JVM with zero dependencies.
 */
object ArcadeServer {
    const val DEFAULT_PORT = 8769

    private val running = AtomicBoolean(false)
    @Volatile private var serverSocket: ServerSocket? = null
    @Volatile var port: Int = DEFAULT_PORT; private set
    @Volatile var currentGame: String = "hub"; private set
    @Volatile var activeNativeApp: String = ""; private set
    @Volatile var hostOverride: String? = null

    /** Optional Android host hooks for launching native TV games & forwarding phone gamepad inputs. */
    @JvmStatic @Volatile var nativeGamesProvider: (() -> JSONObject)? = null
    @JvmStatic @Volatile var onNativeLaunch: ((String) -> Boolean)? = null
    @JvmStatic @Volatile var onNativeInput: ((JSONObject) -> Boolean)? = null
    @JvmStatic @Volatile var onArcadeInput: ((JSONObject) -> Unit)? = null
    @JvmStatic @Volatile var onOpenGamepadSettings: ((String) -> Unit)? = null
    @JvmStatic @Volatile var onOpenPlayGames: (() -> Boolean)? = null

    /** Updates active game mode from Native Android UI and notifies all connected phone controllers. */
    @JvmStatic
    fun setGameState(game: String, nativeApp: String = "") {
        currentGame = game
        activeNativeApp = if (game == "native") nativeApp else ""
        broadcast("state", infoJson().toString())
    }

    /** Current connected phone controller count. */
    @JvmStatic
    fun connectedPlayers(): List<String> {
        val now = System.currentTimeMillis()
        players.entries.removeIf { now - it.value > 120_000L }
        return players.keys.sorted()
    }

    private val sseClients = CopyOnWriteArrayList<SseClient>()
    private val players = java.util.concurrent.ConcurrentHashMap<String, Long>()
    private val pool = Executors.newCachedThreadPool { r -> Thread(r, "tahoe-arcade").apply { isDaemon = true } }

    private class SseClient(val socket: Socket, val out: OutputStream) {
        @Synchronized fun send(event: String, json: String): Boolean {
            return try {
                val payload = "event: $event\ndata: $json\n\n".toByteArray(StandardCharsets.UTF_8)
                out.write(payload)
                out.flush()
                true
            } catch (_: Exception) {
                runCatching { socket.close() }
                false
            }
        }
    }

    /** Starts the Arcade server if not already running and returns the local display URL (`http://127.0.0.1:<port>/`). */
    @JvmStatic
    @JvmOverloads
    @Synchronized
    fun ensureRunning(preferredPort: Int = DEFAULT_PORT): String {
        if (running.get() && serverSocket != null && !serverSocket!!.isClosed) {
            return "http://127.0.0.1:$port/"
        }
        val sock = try {
            ServerSocket().apply {
                reuseAddress = true
                bind(InetSocketAddress("0.0.0.0", preferredPort))
            }
        } catch (_: Exception) {
            ServerSocket().apply {
                reuseAddress = true
                bind(InetSocketAddress("0.0.0.0", 0))
            }
        }
        serverSocket = sock
        port = sock.localPort
        running.set(true)
        pool.execute { acceptLoop(sock) }
        return "http://127.0.0.1:$port/"
    }

    @JvmStatic
    @Synchronized
    fun stop() {
        running.set(false)
        runCatching { serverSocket?.close() }
        serverSocket = null
        sseClients.forEach { runCatching { it.socket.close() } }
        sseClients.clear()
        players.clear()
    }

    /** Best non-loopback IPv4 address on the local Wi-Fi/Ethernet so phones can open the controller URL. */
    @JvmStatic
    fun lanIp(): String {
        hostOverride?.takeIf { it.isNotBlank() }?.let { return it }
        return runCatching {
            val ifaces = NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
            val candidates = ifaces
                .filter { runCatching { it.isUp && !it.isLoopback }.getOrDefault(false) }
                .flatMap { it.inetAddresses.toList() }
                .filterIsInstance<Inet4Address>()
                .map { it.hostAddress.orEmpty() }
                .filter { it.isNotBlank() && !it.startsWith("127.") && !it.startsWith("169.254.") }
            candidates.firstOrNull { it.startsWith("192.168.") || it.startsWith("10.") || it.startsWith("172.") }
                ?: candidates.firstOrNull()
                ?: "127.0.0.1"
        }.getOrDefault("127.0.0.1")
    }

    @JvmStatic
    fun controllerUrl(): String = "http://${lanIp()}:$port/c"

    @JvmStatic
    fun displayUrl(): String = "http://127.0.0.1:$port/"

    private fun acceptLoop(sock: ServerSocket) {
        while (running.get() && !sock.isClosed) {
            val client = try { sock.accept() } catch (_: Exception) { break }
            pool.execute { handleClient(client) }
        }
    }

    private fun handleClient(sock: Socket) {
        try {
            sock.soTimeout = 15_000
            val inp = BufferedInputStream(sock.getInputStream())
            val out = sock.getOutputStream()

            val requestLine = readLine(inp) ?: run { sock.close(); return }
            val parts = requestLine.split(' ')
            if (parts.size < 2) { sock.close(); return }
            val method = parts[0].uppercase()
            val rawPath = parts[1].substringBefore('?')

            val headers = HashMap<String, String>()
            while (true) {
                val line = readLine(inp) ?: break
                if (line.isEmpty()) break
                val idx = line.indexOf(':')
                if (idx > 0) headers[line.substring(0, idx).trim().lowercase()] = line.substring(idx + 1).trim()
            }

            if (method == "OPTIONS") {
                writeResponse(out, 204, "text/plain", ByteArray(0))
                sock.close()
                return
            }

            if (rawPath == "/events") {
                sock.soTimeout = 0
                val hdr = (
                    "HTTP/1.1 200 OK\r\n" +
                        "Content-Type: text/event-stream; charset=utf-8\r\n" +
                        "Cache-Control: no-cache\r\n" +
                        "Connection: keep-alive\r\n" +
                        "Access-Control-Allow-Origin: *\r\n\r\n"
                    ).toByteArray(StandardCharsets.UTF_8)
                out.write(hdr)
                out.flush()
                val sse = SseClient(sock, out)
                sseClients.add(sse)
                sse.send("state", infoJson().toString())
                // Keep socket open until client disconnects
                while (running.get() && !sock.isClosed) {
                    Thread.sleep(15_000)
                    if (!sse.send("ping", "{}")) break
                }
                sseClients.remove(sse)
                runCatching { sock.close() }
                return
            }

            val body = if (method == "POST") {
                val len = headers["content-length"]?.toIntOrNull()?.coerceIn(0, 256 * 1024) ?: 0
                val buf = ByteArray(len)
                var read = 0
                while (read < len) {
                    val n = inp.read(buf, read, len - read)
                    if (n < 0) break
                    read += n
                }
                String(buf, 0, read, StandardCharsets.UTF_8)
            } else ""

            when (rawPath) {
                "/", "/index.html", "/arcade" -> {
                    val bytes = loadAsset("/arcade/index.html")
                    writeResponse(out, 200, "text/html; charset=utf-8", bytes)
                }
                "/c", "/controller", "/controller.html" -> {
                    val bytes = loadAsset("/arcade/controller.html")
                    writeResponse(out, 200, "text/html; charset=utf-8", bytes)
                }
                "/api/info" -> {
                    writeResponse(out, 200, "application/json; charset=utf-8", infoJson().toString().toByteArray(StandardCharsets.UTF_8))
                }
                "/api/native-games" -> {
                    val payload = runCatching { nativeGamesProvider?.invoke() }.getOrNull() ?: JSONObject().apply {
                        put("supported", false)
                        put("imeActive", false)
                        put("a11yActive", false)
                        put("games", JSONArray())
                    }
                    writeResponse(out, 200, "application/json; charset=utf-8", payload.toString().toByteArray(StandardCharsets.UTF_8))
                }
                "/api/launch-native" -> {
                    val obj = runCatching { JSONObject(body) }.getOrElse { JSONObject() }
                    val pkg = obj.optString("package").trim()
                    val name = obj.optString("name").trim().ifEmpty { pkg }
                    val ok = pkg.isNotEmpty() && runCatching { onNativeLaunch?.invoke(pkg) == true }.getOrDefault(false)
                    if (ok) {
                        currentGame = "native"
                        activeNativeApp = name
                        broadcast("state", infoJson().toString())
                    }
                    writeResponse(out, 200, "application/json; charset=utf-8", """{"ok":$ok}""".toByteArray(StandardCharsets.UTF_8))
                }
                "/api/open-gamepad-settings" -> {
                    val obj = runCatching { JSONObject(body) }.getOrElse { JSONObject() }
                    val target = obj.optString("target", "ime")
                    runCatching { onOpenGamepadSettings?.invoke(target) }
                    writeResponse(out, 200, "application/json; charset=utf-8", """{"ok":true}""".toByteArray(StandardCharsets.UTF_8))
                }
                "/api/open-play-games" -> {
                    val ok = runCatching { onOpenPlayGames?.invoke() == true }.getOrDefault(false)
                    writeResponse(out, 200, "application/json; charset=utf-8", """{"ok":$ok}""".toByteArray(StandardCharsets.UTF_8))
                }
                "/api/input" -> {
                    val obj = runCatching { JSONObject(body) }.getOrElse { JSONObject() }
                    val player = obj.optString("player").ifBlank { obj.optString("name") }.trim().take(24)
                    if (player.isNotEmpty()) players[player] = System.currentTimeMillis()
                    val type = obj.optString("type")
                    if (type == "select_game") {
                        val g = obj.optString("game").trim()
                        if (g in listOf("hub", "drift", "dance", "claw", "reflex", "native")) {
                            currentGame = g
                            if (g != "native") activeNativeApp = ""
                        }
                    } else if (type == "launch_native") {
                        val pkg = obj.optString("package").trim()
                        val name = obj.optString("name").trim().ifEmpty { pkg }
                        if (pkg.isNotEmpty() && runCatching { onNativeLaunch?.invoke(pkg) == true }.getOrDefault(false)) {
                            currentGame = "native"
                            activeNativeApp = name
                        }
                    } else if (type == "pad_key" || type == "pad_swipe" || type == "pad_action") {
                        runCatching { onNativeInput?.invoke(obj) }
                    }
                    runCatching { onArcadeInput?.invoke(obj) }
                    broadcast("input", obj.toString())
                    broadcast("state", infoJson().toString())
                    writeResponse(out, 200, "application/json; charset=utf-8", """{"ok":true}""".toByteArray(StandardCharsets.UTF_8))
                }
                "/api/state" -> {
                    val obj = runCatching { JSONObject(body) }.getOrElse { JSONObject() }
                    val g = obj.optString("game").trim()
                    if (g in listOf("hub", "drift", "dance", "claw", "reflex", "native")) {
                        currentGame = g
                        if (g != "native") activeNativeApp = ""
                    }
                    broadcast("state", infoJson().toString())
                    writeResponse(out, 200, "application/json; charset=utf-8", """{"ok":true}""".toByteArray(StandardCharsets.UTF_8))
                }
                else -> {
                    if (rawPath.startsWith("/godot/") && !rawPath.contains("..")) {
                        val assetPath = "/arcade$rawPath"
                        val stream = ArcadeServer::class.java.getResourceAsStream(assetPath)
                            ?: Thread.currentThread().contextClassLoader?.getResourceAsStream(assetPath.removePrefix("/"))
                        if (stream != null) {
                            val bytes = stream.use { it.readBytes() }
                            val mime = when {
                                rawPath.endsWith(".html") -> "text/html; charset=utf-8"
                                rawPath.endsWith(".js") -> "application/javascript; charset=utf-8"
                                rawPath.endsWith(".wasm") -> "application/wasm"
                                rawPath.endsWith(".pck") -> "application/octet-stream"
                                rawPath.endsWith(".png") -> "image/png"
                                rawPath.endsWith(".svg") -> "image/svg+xml"
                                rawPath.endsWith(".json") -> "application/json; charset=utf-8"
                                else -> "application/octet-stream"
                            }
                            writeResponse(out, 200, mime, bytes)
                        } else {
                            writeResponse(out, 404, "text/plain; charset=utf-8", "Not Found".toByteArray(StandardCharsets.UTF_8))
                        }
                    } else {
                        writeResponse(out, 404, "text/plain; charset=utf-8", "Not Found".toByteArray(StandardCharsets.UTF_8))
                    }
                }
            }
            sock.close()
        } catch (_: Exception) {
            runCatching { sock.close() }
        }
    }

    private fun infoJson(): JSONObject {
        val now = System.currentTimeMillis()
        players.entries.removeIf { now - it.value > 120_000L }
        return JSONObject().apply {
            put("host", lanIp())
            put("port", port)
            put("controllerUrl", controllerUrl())
            put("game", currentGame)
            put("activeNativeApp", activeNativeApp)
            put("players", JSONArray(players.keys.sorted()))
        }
    }

    private fun broadcast(event: String, json: String) {
        val dead = ArrayList<SseClient>()
        for (c in sseClients) {
            if (!c.send(event, json)) dead.add(c)
        }
        if (dead.isNotEmpty()) sseClients.removeAll(dead.toSet())
    }

    private fun loadAsset(path: String): ByteArray {
        val stream = ArcadeServer::class.java.getResourceAsStream(path)
            ?: Thread.currentThread().contextClassLoader?.getResourceAsStream(path.removePrefix("/"))
        return stream?.use { it.readBytes() }
            ?: "<h1>Tahoe Arcade asset missing: $path</h1>".toByteArray(StandardCharsets.UTF_8)
    }

    private fun writeResponse(out: OutputStream, code: Int, contentType: String, body: ByteArray) {
        val statusText = when (code) { 200 -> "OK"; 204 -> "No Content"; else -> "Not Found" }
        val hdr = (
            "HTTP/1.1 $code $statusText\r\n" +
                "Content-Type: $contentType\r\n" +
                "Content-Length: ${body.size}\r\n" +
                "Cache-Control: no-store\r\n" +
                "Access-Control-Allow-Origin: *\r\n" +
                "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n" +
                "Access-Control-Allow-Headers: Content-Type\r\n" +
                "Connection: close\r\n\r\n"
            ).toByteArray(StandardCharsets.UTF_8)
        out.write(hdr)
        if (body.isNotEmpty()) out.write(body)
        out.flush()
    }

    private fun readLine(inp: BufferedInputStream): String? {
        val out = ByteArrayOutputStream()
        var prev = -1
        while (true) {
            val b = inp.read()
            if (b == -1) return if (out.size() == 0) null else out.toString("UTF-8")
            if (b == '\n'.code) {
                val bytes = out.toByteArray()
                val len = if (prev == '\r'.code && bytes.isNotEmpty()) bytes.size - 1 else bytes.size
                return String(bytes, 0, len, StandardCharsets.UTF_8)
            }
            out.write(b)
            prev = b
        }
    }
}
