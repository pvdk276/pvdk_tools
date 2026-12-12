package vn.pvdk.navigation.car

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import androidx.core.graphics.createBitmap
import kotlin.math.cos
import kotlin.math.PI

/** Vẽ biển báo Việt Nam thành Bitmap cho màn hình xe (cùng mẫu với TrafficSign bên Flutter). */
object SignBitmaps {
    private const val RED = 0xFFD7141A.toInt()
    private const val BLUE = 0xFF0055A4.toInt()
    private const val YELLOW = 0xFFFFCC00.toInt()

    /** code: max_speed | min_speed | no_stopping | no_parking | parking | các mã RoadSign; null nếu không biết vẽ. */
    fun draw(code: String, value: String?, px: Int = 192): Bitmap? {
        val bmp = createBitmap(px, px)
        val c = Canvas(bmp)
        val s = px.toFloat()
        val cx = s / 2
        val r = s / 2
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        val compact = value?.replace(" ", "")

        fun text(t: String, size: Float, color: Int, dy: Float = 0f) {
            val tp = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                textSize = size
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val fm = tp.fontMetrics
            c.drawText(t, cx, cx + dy - (fm.ascent + fm.descent) / 2, tp)
        }

        fun prohibition() {
            p.color = Color.WHITE; c.drawCircle(cx, cx, r, p)
            p.color = RED; c.drawCircle(cx, cx, r * .96f, p)
            p.color = Color.WHITE; c.drawCircle(cx, cx, r * .76f, p)
        }

        fun blueSquare() {
            p.color = BLUE
            c.drawRoundRect(RectF(0f, 0f, s, s), s * .14f, s * .14f, p)
            val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = s * .035f; color = Color.WHITE }
            c.drawRoundRect(RectF(s * .05f, s * .05f, s * .95f, s * .95f), s * .1f, s * .1f, stroke)
        }

        when (code) {
            "max_speed" -> { prohibition(); text(value ?: "", r * (if ((value?.length ?: 0) >= 3) .78f else .95f), Color.BLACK) }
            "min_speed" -> {
                p.color = Color.WHITE; c.drawCircle(cx, cx, r, p)
                p.color = BLUE; c.drawCircle(cx, cx, r * .96f, p)
                text(value ?: "", r * (if ((value?.length ?: 0) >= 3) .8f else 1f), Color.WHITE)
            }
            "no_stopping", "no_parking" -> {
                p.color = Color.WHITE; c.drawCircle(cx, cx, r, p)
                p.color = RED; c.drawCircle(cx, cx, r * .96f, p)
                p.color = BLUE; c.drawCircle(cx, cx, r * .74f, p)
                val bar = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = RED; strokeWidth = r * .2f }
                val d = (r * .74f * cos(PI / 4)).toFloat()
                c.save()
                c.clipPath(Path().apply { addCircle(cx, cx, r * .74f, Path.Direction.CW) })
                c.drawLine(cx - d, cx - d, cx + d, cx + d, bar)
                if (code == "no_stopping") c.drawLine(cx + d, cx - d, cx - d, cx + d, bar)
                c.restore()
            }
            "parking" -> { blueSquare(); text("P", s * .62f, Color.WHITE) }
            "one_way" -> {
                blueSquare()
                p.color = Color.WHITE
                c.drawPath(Path().apply {
                    moveTo(cx, s * .18f); lineTo(s * .78f, s * .5f); lineTo(s * .58f, s * .5f)
                    lineTo(s * .58f, s * .82f); lineTo(s * .42f, s * .82f); lineTo(s * .42f, s * .5f)
                    lineTo(s * .22f, s * .5f); close()
                }, p)
            }
            "toll" -> { blueSquare(); text("THU", s * .24f, Color.WHITE, -r * .2f); text("PHÍ", s * .24f, Color.WHITE, r * .24f) }
            "speed_camera" -> {
                p.color = RED
                c.drawPath(Path().apply { moveTo(cx, s * .04f); lineTo(s * .98f, s * .92f); lineTo(s * .02f, s * .92f); close() }, p)
                p.color = YELLOW
                c.drawPath(Path().apply { moveTo(cx, s * .2f); lineTo(s * .84f, s * .83f); lineTo(s * .16f, s * .83f); close() }, p)
                // Máy ảnh đơn giản: thân + ống kính.
                p.color = Color.BLACK
                c.drawRoundRect(RectF(s * .36f, s * .52f, s * .64f, s * .72f), s * .03f, s * .03f, p)
                c.drawRect(RectF(s * .43f, s * .48f, s * .52f, s * .53f), p)
                p.color = YELLOW; c.drawCircle(cx, s * .62f, s * .06f, p)
            }
            "no_overtaking" -> { prohibition(); drawPair(c, cx, r) }
            "no_left_turn", "no_right_turn" -> { prohibition(); drawNoTurn(c, cx, r, left = code == "no_left_turn") }
            "no_u_turn" -> { prohibition(); drawNoUTurn(c, cx, r) }
            "no_cars" -> { prohibition(); text("🚗", r * .95f, Color.BLACK) }
            "no_trucks" -> { prohibition(); text("🚚", r * .95f, Color.BLACK) }
            "no_motorcycles" -> { prohibition(); text("🏍", r * .95f, Color.BLACK) }
            "no_motor_vehicles" -> { prohibition(); text("🚗", r * .6f, Color.BLACK, -r * .26f); text("🏍", r * .6f, Color.BLACK, r * .3f) }
            "max_weight" -> { prohibition(); text(compact ?: "", r * (if ((compact?.length ?: 0) > 3) .5f else .62f), Color.BLACK) }
            "max_height", "max_width" -> {
                prohibition()
                text(compact ?: "", r * (if ((compact?.length ?: 0) > 4) .42f else .5f), Color.BLACK)
                p.color = Color.BLACK
                val t = r * .16f
                for (sg in listOf(-1f, 1f)) {
                    val path = Path()
                    if (code == "max_height") {
                        val ty = cx + sg * r * .38f
                        path.moveTo(cx, ty); path.lineTo(cx - t, ty + sg * t * 1.1f); path.lineTo(cx + t, ty + sg * t * 1.1f)
                    } else {
                        val tx = cx + sg * r * .52f
                        path.moveTo(tx, cx); path.lineTo(tx + sg * t * 1.1f, cx - t); path.lineTo(tx + sg * t * 1.1f, cx + t)
                    }
                    path.close()
                    c.drawPath(path, p)
                }
            }
            else -> return null
        }
        return bmp
    }

    /** P.123a / P.123b cấm rẽ trái / phải: mũi tên rẽ đen + gạch chéo đỏ (trên trái → dưới phải). */
    private fun drawNoTurn(c: Canvas, cx: Float, r: Float, left: Boolean) {
        val sg = if (left) -1f else 1f
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = r * .14f; color = Color.BLACK
            strokeCap = Paint.Cap.BUTT; strokeJoin = Paint.Join.ROUND
        }
        // Thân mũi tên: đi lên rồi bẻ sang trái / phải.
        val bendY = cx - r * .12f
        c.drawPath(Path().apply {
            moveTo(cx - sg * r * .14f, cx + r * .5f)
            lineTo(cx - sg * r * .14f, bendY + r * .14f)
            quadTo(cx - sg * r * .14f, bendY - r * .1f, cx + sg * r * .1f, bendY - r * .1f)
            lineTo(cx + sg * r * .2f, bendY - r * .1f)
        }, stroke)
        // Đầu mũi tên.
        val tipX = cx + sg * r * .5f
        val baseX = cx + sg * r * .2f
        c.drawPath(Path().apply {
            moveTo(tipX, bendY - r * .1f); lineTo(baseX, bendY - r * .34f); lineTo(baseX, bendY + r * .14f); close()
        }, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK })
        val d = (r * .76f * cos(PI / 4)).toFloat()
        c.drawLine(cx - d, cx - d, cx + d, cx + d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = RED; strokeWidth = r * .16f })
    }

    /** P.124a cấm quay đầu: mũi tên chữ U (đi lên, vòng sang trái, quay xuống) + gạch chéo đỏ. */
    private fun drawNoUTurn(c: Canvas, cx: Float, r: Float) {
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = r * .14f; color = Color.BLACK; strokeJoin = Paint.Join.ROUND
        }
        val right = cx + r * .2f
        val left = cx - r * .24f
        val top = cx - r * .12f
        c.drawPath(Path().apply {
            moveTo(right, cx + r * .5f)
            lineTo(right, top)
            arcTo(RectF(left, top - r * .22f, right, top + r * .22f), 0f, -180f, false)
            lineTo(left, cx + r * .1f)
        }, stroke)
        // Đầu mũi tên hướng xuống.
        c.drawPath(Path().apply {
            moveTo(left, cx + r * .42f); lineTo(left - r * .2f, cx + r * .1f); lineTo(left + r * .2f, cx + r * .1f); close()
        }, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK })
        val d = (r * .76f * cos(PI / 4)).toFloat()
        c.drawLine(cx - d, cx - d, cx + d, cx + d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = RED; strokeWidth = r * .16f })
    }

    /** P.125 cấm vượt: hai xe nhìn từ sau (xe trái đỏ, xe phải đen), vẽ khối đơn giản. */
    private fun drawPair(c: Canvas, cx: Float, r: Float) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        for ((dx, color) in listOf(-r * .3f to RED, r * .3f to Color.BLACK)) {
            p.color = color
            val x = cx + dx
            c.drawRoundRect(RectF(x - r * .2f, cx - r * .36f, x + r * .2f, cx + r * .36f), r * .08f, r * .08f, p)
            p.color = Color.WHITE
            c.drawRect(RectF(x - r * .13f, cx - r * .24f, x + r * .13f, cx - r * .08f), p)
        }
    }
}
