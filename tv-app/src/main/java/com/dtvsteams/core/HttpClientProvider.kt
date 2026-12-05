package com.dtvsteams.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.ConnectionPool
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

object HttpClientProvider {
    const val DEFAULT_MOBILE_UA =
        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"

    val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectionPool(ConnectionPool(4, 30, TimeUnit.SECONDS))
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .writeTimeout(15, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()
    }

    suspend fun getString(
        url: String,
        headers: Map<String, String> = emptyMap(),
        timeoutSec: Long = 12L
    ): Pair<Int, String> = withContext(Dispatchers.IO) {
        val c = if (timeoutSec == 15L) client else client.newBuilder()
            .readTimeout(timeoutSec, TimeUnit.SECONDS)
            .build()
        val req = Request.Builder().url(url).apply {
            headers.forEach { (k, v) -> header(k, v) }
        }.build()
        c.newCall(req).execute().use { resp ->
            val body = resp.body?.string() ?: ""
            resp.code to body
        }
    }

    suspend fun postForm(
        url: String,
        formBody: String,
        headers: Map<String, String> = emptyMap(),
        timeoutSec: Long = 12L
    ): Pair<Int, String> = withContext(Dispatchers.IO) {
        val c = if (timeoutSec == 15L) client else client.newBuilder()
            .readTimeout(timeoutSec, TimeUnit.SECONDS)
            .build()
        val body = formBody.toRequestBody("application/x-www-form-urlencoded; charset=utf-8".toMediaType())
        val req = Request.Builder().url(url).post(body).apply {
            headers.forEach { (k, v) -> header(k, v) }
        }.build()
        c.newCall(req).execute().use { resp ->
            val text = resp.body?.string() ?: ""
            resp.code to text
        }
    }

    suspend fun postJson(
        url: String,
        jsonBody: String,
        headers: Map<String, String> = emptyMap(),
        timeoutSec: Long = 12L
    ): Pair<Int, String> = withContext(Dispatchers.IO) {
        val c = if (timeoutSec == 15L) client else client.newBuilder()
            .readTimeout(timeoutSec, TimeUnit.SECONDS)
            .build()
        val body = jsonBody.toRequestBody("application/json; charset=utf-8".toMediaType())
        val req = Request.Builder().url(url).post(body).apply {
            headers.forEach { (k, v) -> header(k, v) }
        }.build()
        c.newCall(req).execute().use { resp ->
            val text = resp.body?.string() ?: ""
            resp.code to text
        }
    }

    fun getBytesBlocking(
        url: String,
        headers: Map<String, String> = emptyMap(),
        timeoutSec: Long = 20L
    ): ByteArray {
        val c = client.newBuilder()
            .readTimeout(timeoutSec, TimeUnit.SECONDS)
            .build()
        val req = Request.Builder().url(url).apply {
            headers.forEach { (k, v) -> header(k, v) }
        }.build()
        c.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) {
                throw HttpStatusException(resp.code, "HTTP ${resp.code}")
            }
            return resp.body?.bytes() ?: throw IOException("Empty response body")
        }
    }
}

class HttpStatusException(val statusCode: Int, message: String) : IOException(message)
