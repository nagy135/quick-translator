package io.github.nagy135.quicktranslator

import kotlin.coroutines.ContinuationInterceptor
import kotlinx.coroutines.*
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Test

class ServerTest {
    private val http = MockWebServer()
    private val server = Server("http://127.0.0.1:${http.port}", "test-token")

    @After fun close() = http.shutdown()

    private fun enqueue(handle: (WebSocket, JSONObject) -> Unit) {
        http.enqueue(MockResponse().withWebSocketUpgrade(object : WebSocketListener() {
            override fun onMessage(webSocket: WebSocket, text: String) {
                handle(webSocket, JSONObject(text))
            }
            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                webSocket.close(1000, null)
            }
        }))
    }

    private fun reply(result: String) = enqueue { socket, json ->
        socket.send(JSONObject().put("type", "result").put("id", json.getString("id"))
            .put("result", result).toString())
    }

    @Test fun healthAndTranslation() = runBlocking {
        http.enqueue(MockResponse().setResponseCode(204))
        server.check()
        val check = http.takeRequest()
        assertEquals("/healthz", check.path)
        assertEquals("Bearer test-token", check.getHeader("Authorization"))

        val input = CompletableDeferred<JSONObject>()
        enqueue { socket, json ->
            input.complete(json)
            socket.send("""{"type":"result","id":"${json.getString("id")}","result":"Für mich."}""")
        }
        assertEquals("Für mich.", server.translate("For me.", Mode.EN_DE, true))
        val request = http.takeRequest()
        assertEquals("/v1/ws", request.path)
        assertEquals("Bearer test-token", request.getHeader("Authorization"))
        val json = input.await()
        assertEquals("translate", json.getString("type"))
        assertEquals("For me.", json.getString("text"))
        assertEquals("en-de", json.getString("mode"))
        assertTrue(json.getBoolean("prettify"))
    }

    @Test fun rejectInvalidResultsAndRedirects() = runBlocking {
        reply(" ")
        enqueue { socket, _ -> socket.send("""{"type":"result","id":"old","result":"stale"}""") }
        enqueue { socket, _ -> socket.send("bad json") }
        http.enqueue(MockResponse().setResponseCode(401))
        http.enqueue(MockResponse().setResponseCode(307).addHeader("Location", "/elsewhere"))
        repeat(5) {
            try {
                server.translate("Hallo", Mode.DE_EN, false)
                fail("Accepted a bad response")
            } catch (_: ServerError) {}
        }
        assertEquals(5, http.requestCount)
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test fun editingCancelsAndOnlyCurrentAnswerCanBeCopied() = runBlocking {
        Dispatchers.setMain(coroutineContext[ContinuationInterceptor] as CoroutineDispatcher)
        try {
            val history = TestHistory()
            val model = Translator { history.it() }
            val started = CompletableDeferred<String>()
            val cancelled = CompletableDeferred<String>()
            enqueue { _, json ->
                val event = if (json.getString("type") == "cancel") cancelled else started
                event.complete(json.getString("id"))
            }
            model.edit("alt")
            model.submit(server)
            model.submit(server)
            val id = withTimeout(3000) { started.await() }
            model.edit("neu")
            assertFalse(model.busy)
            assertEquals(id, withTimeout(3000) { cancelled.await() })
            reply("new")
            model.submit(server)
            withTimeout(3000) { while (model.busy) delay(10) }
            assertEquals(2, http.requestCount)
            assertEquals(listOf("alt", "neu"), history.rows.map { it.text })
            assertEquals(listOf(null, "new"), history.rows.map { it.result })
            assertEquals("new", model.result)
            assertTrue(model.pendingCopy)
            model.copied()
            model.edit(direction = Mode.FIX)
            assertEquals("neu", model.text)
            enqueue { socket, json ->
                socket.send("""{"type":"error","id":"${json.getString("id")}","error":"busy"}""")
            }
            model.submit(server)
            withTimeout(3000) { while (model.busy) delay(10) }
            assertTrue(model.error!!.contains("busy"))
            assertFalse(model.pendingCopy)
            assertEquals("", model.result)
        } finally {
            Dispatchers.resetMain()
        }
    }
}
