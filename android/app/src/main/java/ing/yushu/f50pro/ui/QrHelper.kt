package ing.yushu.f50pro.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color as AndroidColor
import android.net.Uri
import com.google.zxing.*
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.multi.qrcode.QRCodeMultiReader
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel

import ing.yushu.f50pro.PairingParser

object QrHelper {
    fun generateQrBitmap(content: String, sizePx: Int = 512): Bitmap? {
        if (content.isBlank()) return null
        return runCatching {
            val hints = mapOf(
                EncodeHintType.CHARACTER_SET to "UTF-8",
                EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
                EncodeHintType.MARGIN to 1
            )
            val matrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, sizePx, sizePx, hints)
            val pixels = IntArray(sizePx * sizePx)
            for (y in 0 until sizePx) {
                val offset = y * sizePx
                for (x in 0 until sizePx) {
                    pixels[offset + x] = if (matrix[x, y]) AndroidColor.BLACK else AndroidColor.WHITE
                }
            }
            Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888).apply {
                setPixels(pixels, 0, sizePx, 0, 0, sizePx, sizePx)
            }
        }.getOrNull()
    }

    /**
     * Decodes one or more QR codes from an image URI (supports multi-QR images such as the full boss handover card!).
     */
    fun decodeQrFromUri(context: Context, uri: Uri): List<String> {
        val raw = runCatching {
            context.contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream)
            }
        }.getOrNull() ?: return emptyList()

        // Try original (capped to 2400px max edge for memory safety) and bottom-half crop for tall cards
        val bitmapsToTry = mutableListOf<Bitmap>()
        val mainBmp = downscaleIfHuge(raw, 2400)
        bitmapsToTry.add(mainBmp)
        if (mainBmp.height > mainBmp.width * 1.3f) {
            val cropY = (mainBmp.height * 0.72f).toInt().coerceIn(0, mainBmp.height - 1)
            val cropH = mainBmp.height - cropY
            if (cropH > 80) {
                runCatching {
                    bitmapsToTry.add(Bitmap.createBitmap(mainBmp, 0, cropY, mainBmp.width, cropH))
                }
            }
        }

        val results = linkedSetOf<String>()
        val hints = mapOf(
            DecodeHintType.TRY_HARDER to true,
            DecodeHintType.CHARACTER_SET to "UTF-8",
            DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE)
        )

        for (bmp in bitmapsToTry) {
            val w = bmp.width
            val h = bmp.height
            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            val source = RGBLuminanceSource(w, h, pixels)

            for (binarizer in listOf(HybridBinarizer(source), GlobalHistogramBinarizer(source))) {
                val bin = BinaryBitmap(binarizer)
                runCatching {
                    QRCodeMultiReader().decodeMultiple(bin, hints).forEach { r ->
                        if (!r.text.isNullOrBlank()) results.add(r.text)
                    }
                }
                if (results.isEmpty()) {
                    runCatching {
                        val single = MultiFormatReader().decode(bin, hints)
                        if (!single.text.isNullOrBlank()) results.add(single.text)
                    }
                }
            }
            if (results.any { PairingParser.parse(it) != null }) break
        }
        return results.toList()
    }

    private fun downscaleIfHuge(bmp: Bitmap, maxEdge: Int): Bitmap {
        val edge = maxOf(bmp.width, bmp.height)
        if (edge <= maxEdge) return bmp
        val scale = maxEdge.toFloat() / edge.toFloat()
        return Bitmap.createScaledBitmap(
            bmp,
            (bmp.width * scale).toInt().coerceAtLeast(1),
            (bmp.height * scale).toInt().coerceAtLeast(1),
            true
        )
    }
}
