package io.github.nagy135.quicktranslator

import java.io.IOException
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONException
import org.json.JSONObject

enum class Mode(val id: String, val label: String, val action: String = "Translate") {
    DE_EN("de-en", "DE → EN"),
    EN_DE("en-de", "EN → DE"),
    FIX("fix-de", "DE → DE", "Fix German");

    fun next() = entries[(ordinal + 1) % entries.size]
}

class Server(val address: String, val token: String) {
    fun valid(): Boolean {
        val url = address.toHttpUrlOrNull() ?: return false
        return (url.isHttps || (BuildConfig.DEBUG && url.host == "127.0.0.1")) &&
            url.username.isEmpty() && url.password.isEmpty() && url.query == null &&
            url.fragment == null && token.isNotEmpty() && token.all { it in '!'..'~' }
    }

    private fun request(path: String): Request {
        if (!valid()) throw ServerError("Check the server URL and token.")
        return Request.Builder().url("${address.trimEnd('/')}/$path")
            .header("Authorization", "Bearer $token").build()
    }

    suspend fun check() = suspendCancellableCoroutine<Unit> { continuation ->
        val call = client.newCall(request("healthz"))
        continuation.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) = continuation.resumeWithException(e)

            override fun onResponse(call: Call, response: Response) {
                response.use {
                    if (it.code == 204) continuation.resume(Unit)
                    else continuation.resumeWithException(httpError(it.code))
                }
            }
        })
    }

    suspend fun translate(text: String, mode: Mode, prettify: Boolean): String {
        val id = UUID.randomUUID().toString()
        val message = JSONObject().put("type", "translate").put("id", id)
            .put("text", text).put("mode", mode.id).put("prettify", prettify).toString()
        if (message.toByteArray().size > 128 * 1024) throw ServerError("Try a shorter passage.")

        return withTimeoutOrNull(105_000) {
            suspendCancellableCoroutine<String> { continuation ->
                val socket = client.newWebSocket(request("v1/ws"), object : WebSocketListener() {
                    // OkHttp serializes listener calls. A close can follow an answer.
                    private var answered = false

                    override fun onOpen(webSocket: WebSocket, response: Response) {
                        if (continuation.isActive) webSocket.send(message)
                    }

                    override fun onMessage(webSocket: WebSocket, text: String) {
                        if (answered) return
                        answered = true
                        try {
                            continuation.resume(parseReply(id, text))
                        } catch (e: ServerError) {
                            continuation.resumeWithException(e)
                        }
                        webSocket.close(1000, null)
                    }

                    override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                        webSocket.close(1000, null)
                        if (!answered) continuation.resumeWithException(IOException())
                        answered = true
                    }

                    override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                        if (!answered) continuation.resumeWithException(
                            response?.let { httpError(it.code) } ?: IOException(t)
                        )
                    }
                })
                continuation.invokeOnCancellation {
                    socket.send(JSONObject().put("type", "cancel").put("id", id).toString())
                    socket.close(1000, "cancelled")
                }
            }
        } ?: throw ServerError("Translation timed out. Try again.")
    }

    private fun parseReply(id: String, text: String): String {
        val invalid = ServerError("No complete answer. Try again.")
        val reply = try { JSONObject(text) } catch (_: JSONException) { throw invalid }
        if (reply.opt("id") != id) throw invalid
        if (reply.opt("type") == "error") throw ServerError(when (reply.optString("error")) {
            "busy" -> "Server busy. Try again in a moment."
            "timeout" -> "Translation timed out. Try again."
            else -> "No complete answer. Check Claude on the server."
        })
        if (reply.opt("type") != "result") throw invalid
        return (reply.opt("result") as? String)?.takeIf { it.isNotBlank() } ?: throw invalid
    }

    private fun httpError(code: Int) = ServerError(
        if (code == 401) "Token rejected. Check your server settings."
        else "Unexpected response ($code). Check the server URL."
    )

    companion object {
        const val DEFAULT_URL = "https://nixpi.tail6650cb.ts.net:8446"
        private val client = OkHttpClient.Builder()
            .connectTimeout(6, TimeUnit.SECONDS)
            .callTimeout(12, TimeUnit.SECONDS)
            .pingInterval(15, TimeUnit.SECONDS)
            .followRedirects(false)
            .retryOnConnectionFailure(false)
            .build()
    }
}

class ServerError(message: String) : IOException(message)

fun IOException.userMessage() = if (this is ServerError) message.orEmpty()
    else "Can’t reach the server. Check Tailscale and server settings."
