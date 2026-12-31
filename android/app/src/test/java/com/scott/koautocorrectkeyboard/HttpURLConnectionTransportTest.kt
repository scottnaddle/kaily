package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.HttpRequest
import com.scott.koautocorrectkeyboard.core.HttpURLConnectionTransport
import com.scott.koautocorrectkeyboard.core.TransportFailure
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import kotlin.concurrent.thread

class HttpURLConnectionTransportTest {
    private class TestServer(handler: (Socket) -> Unit) : AutoCloseable {
        private val serverSocket = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
        private val acceptThread = thread(isDaemon = true, name = "test-http-server") {
            while (!serverSocket.isClosed) {
                val client = try {
                    serverSocket.accept()
                } catch (_: Exception) {
                    break
                }
                thread(isDaemon = true) {
                    client.use { socket ->
                        try {
                            Companion.readHeaders(socket)
                            handler(socket)
                        } catch (_: Exception) {
                        }
                    }
                }
            }
        }

        val baseUrl: String
            get() = "http://127.0.0.1:${serverSocket.localPort}"

        override fun close() {
            runCatching { serverSocket.close() }
            acceptThread.interrupt()
        }
    }

    private companion object {
        fun readHeaders(socket: Socket) {
            val reader = socket.getInputStream().bufferedReader(Charsets.UTF_8)
            while (true) {
                val line = reader.readLine() ?: break
                if (line.isEmpty()) break
            }
        }
    }

    private fun respond(
        socket: Socket,
        statusLine: String,
        body: ByteArray,
        contentType: String? = null
    ) {
        val output = socket.getOutputStream()
        val header = buildString {
            append("HTTP/1.1 $statusLine\r\n")
            if (contentType != null) {
                append("Content-Type: $contentType\r\n")
            }
            append("Content-Length: ${body.size}\r\n")
            append("Connection: close\r\n\r\n")
        }
        output.write(header.toByteArray(Charsets.US_ASCII))
        if (body.isNotEmpty()) {
            output.write(body)
        }
        output.flush()
    }

    @Test
    fun testEmptyErrorBody404ReturnsResponseWithoutThrowing() = runBlocking {
        val server = TestServer { socket ->
            respond(socket, "404 Not Found", ByteArray(0))
        }
        try {
            val response = HttpURLConnectionTransport().execute(
                HttpRequest(
                    url = "${server.baseUrl}/empty404",
                    method = "GET",
                    connectTimeoutMs = 2_000,
                    readTimeoutMs = 2_000
                )
            )
            assertEquals(404, response.statusCode)
            assertEquals("", response.body)
        } finally {
            server.close()
        }
    }

    @Test
    fun testDelayedResponseTimesOutAsTransportFailureTimeout() = runBlocking {
        val server = TestServer { socket ->
            Thread.sleep(1_000)
            respond(socket, "200 OK", "late".toByteArray(Charsets.UTF_8))
        }
        try {
            try {
                HttpURLConnectionTransport().execute(
                    HttpRequest(
                        url = "${server.baseUrl}/slow",
                        method = "GET",
                        connectTimeoutMs = 2_000,
                        readTimeoutMs = 100
                    )
                )
                fail("Expected timeout")
            } catch (failure: TransportFailure.Timeout) {
                // Expected.
            }
        } finally {
            server.close()
        }
    }

    @Test
    fun testNonAsciiUtf8BodyRoundTrip() = runBlocking {
        val expected = "안녕하세요. café ✅"
        val server = TestServer { socket ->
            respond(
                socket = socket,
                statusLine = "200 OK",
                body = expected.toByteArray(Charsets.UTF_8),
                contentType = "application/json; charset=utf-8"
            )
        }
        try {
            val response = HttpURLConnectionTransport().execute(
                HttpRequest(
                    url = "${server.baseUrl}/utf8",
                    method = "GET",
                    connectTimeoutMs = 2_000,
                    readTimeoutMs = 2_000
                )
            )
            assertEquals(200, response.statusCode)
            assertEquals(expected, response.body)
        } finally {
            server.close()
        }
    }
}
