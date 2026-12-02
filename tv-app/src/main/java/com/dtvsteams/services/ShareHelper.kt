package com.dtvsteams.services

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import com.dtvsteams.catalog.CatalogEpisode
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import java.net.URLEncoder

object ShareHelper {
    fun buildShareUrl(episode: CatalogEpisode, partIndex: Int): String {
        val epId = URLEncoder.encode(episode.id, "UTF-8")
        val partNum = partIndex + 1
        return if (partNum > 1) {
            "https://dtvsteams.pages.dev/?ep=$epId&part=$partNum"
        } else {
            "https://dtvsteams.pages.dev/?ep=$epId"
        }
    }

    fun generateQrBitmap(content: String, sizePx: Int = 260): Bitmap? {
        return try {
            val matrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, sizePx, sizePx)
            val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.RGB_565)
            for (x in 0 until sizePx) {
                for (y in 0 until sizePx) {
                    bmp.setPixel(x, y, if (matrix[x, y]) Color.BLACK else Color.WHITE)
                }
            }
            bmp
        } catch (_: Throwable) {
            null
        }
    }

    fun copyToClipboard(context: Context, text: String) {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        cm.setPrimaryClip(ClipData.newPlainText("dTVSteams Share URL", text))
    }

    fun shareText(context: Context, text: String, title: String = "分享連結"): Boolean {
        return runCatching {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
                putExtra(Intent.EXTRA_SUBJECT, title)
            }
            context.startActivity(Intent.createChooser(intent, title).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
            true
        }.getOrDefault(false)
    }
}
