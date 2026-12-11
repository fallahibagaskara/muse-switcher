package com.fallahibagaskara.museswitcher

import android.app.Activity
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * Programmatic Views UI — no XML layouts, so there are no resource
 * references to get wrong, and dark mode is one palette switch. Visual
 * language follows the iOS redesign: cards, coloured initial avatars,
 * green/orange/red quota bars.
 */
class Ui(val activity: Activity) {
    val dark: Boolean =
        (activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    val bg = if (dark) Color.parseColor("#101218") else Color.parseColor("#F4F5F8")
    val card = if (dark) Color.parseColor("#1B1E29") else Color.WHITE
    val text = if (dark) Color.parseColor("#F2F3F7") else Color.parseColor("#16181F")
    val muted = if (dark) Color.parseColor("#9AA0B4") else Color.parseColor("#6B7186")
    val line = if (dark) Color.parseColor("#2A2E3E") else Color.parseColor("#E3E6EE")
    val accent = Color.parseColor("#2462EA")
    val danger = Color.parseColor("#DC2626")

    fun dp(v: Int): Int = (v * activity.resources.displayMetrics.density).toInt()

    fun rounded(fill: Int, radiusDp: Int = 16, stroke: Int? = null): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(fill)
            cornerRadius = dp(radiusDp).toFloat()
            if (stroke != null) setStroke(dp(1), stroke)
        }

    fun column(vararg children: View): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        children.forEach { addView(it) }
    }

    fun row(vararg children: View): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        children.forEach { addView(it) }
    }

    fun lp(
        width: Int = ViewGroup.LayoutParams.MATCH_PARENT,
        height: Int = ViewGroup.LayoutParams.WRAP_CONTENT,
        weight: Float = 0f, top: Int = 0, bottom: Int = 0, start: Int = 0, end: Int = 0
    ): LinearLayout.LayoutParams = LinearLayout.LayoutParams(width, height, weight).apply {
        topMargin = dp(top); bottomMargin = dp(bottom)
        marginStart = dp(start); marginEnd = dp(end)
    }

    val wrap: Int get() = ViewGroup.LayoutParams.WRAP_CONTENT
    val match: Int get() = ViewGroup.LayoutParams.MATCH_PARENT

    fun title(s: String, size: Float = 24f): TextView = TextView(activity).apply {
        text = s; textSize = size; setTextColor(this@Ui.text)
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    }

    fun label(s: String, size: Float = 15f, color: Int = text, bold: Boolean = false): TextView =
        TextView(activity).apply {
            text = s; textSize = size; setTextColor(color)
            if (bold) typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setLineSpacing(0f, 1.15f)
        }

    fun mutedLabel(s: String, size: Float = 13f): TextView = label(s, size, muted)

    fun cardView(content: View, onClick: (() -> Unit)? = null): LinearLayout =
        LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(card, 18, line)
            setPadding(dp(16), dp(14), dp(16), dp(14))
            elevation = dp(1).toFloat()
            addView(content)
            if (onClick != null) { isClickable = true; setOnClickListener { onClick() } }
        }

    fun button(s: String, primary: Boolean = false, dangerBtn: Boolean = false, onClick: () -> Unit): Button =
        Button(activity).apply {
            text = s; isAllCaps = false; textSize = 14f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            when {
                primary -> { background = rounded(accent, 12); setTextColor(Color.WHITE) }
                dangerBtn -> { background = rounded(card, 12, line); setTextColor(danger) }
                else -> { background = rounded(card, 12, line); setTextColor(this@Ui.text) }
            }
            setPadding(dp(14), dp(8), dp(14), dp(8))
            minHeight = dp(42); minimumHeight = dp(42)
            setOnClickListener { onClick() }
        }

    fun chip(s: String, selected: Boolean, onClick: () -> Unit): Button = Button(activity).apply {
        text = s; isAllCaps = false; textSize = 13f
        background = if (selected) rounded(accent, 20) else rounded(card, 20, line)
        setTextColor(if (selected) Color.WHITE else this@Ui.text)
        setPadding(dp(12), dp(4), dp(12), dp(4))
        minHeight = dp(36); minimumHeight = dp(36)
        setOnClickListener { onClick() }
    }

    fun input(hintText: String, value: String = "", multiline: Boolean = false, minLines: Int = 1): EditText =
        EditText(activity).apply {
            hint = hintText; setText(value)
            textSize = 15f; setTextColor(this@Ui.text); setHintTextColor(muted)
            background = rounded(card, 12, line)
            setPadding(dp(14), dp(12), dp(14), dp(12))
            if (multiline) {
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                gravity = Gravity.TOP or Gravity.START
                this.minLines = minLines
            } else {
                inputType = InputType.TYPE_CLASS_TEXT
                isSingleLine = true
            }
        }

    fun check(s: String, checked: Boolean): CheckBox = CheckBox(activity).apply {
        text = s; isChecked = checked; textSize = 15f; setTextColor(this@Ui.text)
    }

    fun avatar(name: String, colorHex: String, sizeDp: Int = 44): TextView = TextView(activity).apply {
        text = name.trim().take(1).uppercase().ifEmpty { "?" }
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        textSize = sizeDp * 0.42f
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(try { Color.parseColor(colorHex) } catch (e: Exception) { accent })
        }
        layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
    }

    fun spacer(h: Int): View = View(activity).apply {
        layoutParams = LinearLayout.LayoutParams(match, dp(h))
    }

    fun scroll(content: View): ScrollView = ScrollView(activity).apply {
        setBackgroundColor(bg)
        isFillViewport = true
        addView(content)
    }

    fun page(vararg children: View): ScrollView {
        val col = column(*children)
        col.setPadding(dp(18), dp(18), dp(18), dp(32))
        return scroll(col)
    }

    /** Quota bar: remaining percent, green > 40, orange > 15, red below. */
    fun quotaBar(remainingPercent: Int): View = object : View(activity) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        override fun onDraw(canvas: Canvas) {
            val r = height / 2f
            paint.color = line
            canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), r, r, paint)
            val pct = remainingPercent.coerceIn(0, 100)
            if (pct == 0) return
            paint.color = when {
                pct > 40 -> Color.parseColor("#22C55E")
                pct > 15 -> Color.parseColor("#F59E0B")
                else -> Color.parseColor("#EF4444")
            }
            val w = maxOf(height.toFloat(), width * pct / 100f)
            canvas.drawRoundRect(RectF(0f, 0f, w, height.toFloat()), r, r, paint)
        }
    }.apply { layoutParams = LinearLayout.LayoutParams(match, dp(8)) }
}
