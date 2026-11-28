package expo.modules.textselectable

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Typeface
import android.icu.text.BreakIterator
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.text.TextUtils
import android.text.style.AbsoluteSizeSpan
import android.text.style.ForegroundColorSpan
import android.text.style.MetricAffectingSpan
import android.text.style.StyleSpan
import android.text.style.TypefaceSpan
import android.util.TypedValue
import android.view.ActionMode
import android.view.Gravity
import android.view.Menu
import android.view.MenuItem
import android.widget.TextView
import expo.modules.kotlin.AppContext
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import expo.modules.kotlin.records.Field
import expo.modules.kotlin.records.Record
import expo.modules.kotlin.viewevent.EventDispatcher
import expo.modules.kotlin.views.ExpoView
import kotlin.math.roundToInt

class SelectableMenuItem : Record {
  @Field var action: String = ""
  @Field var title: String? = null
  @Field var system: Boolean = false
  @Field var minLength: Int? = null
  @Field var maxLength: Int? = null
}

data class SelectableRun(
  @Field var text: String = "",
  @Field var fontFamily: String? = null,
  @Field var fontWeight: String? = null,
  @Field var fontSize: Double? = null,
  @Field var letterSpacing: Double? = null,
  @Field var color: Int? = null,
) : Record

data class SelectableContent(
  @Field var runs: List<SelectableRun> = emptyList(),
  @Field var fontSize: Double = 14.0,
  @Field var lineHeight: Double? = null,
  @Field var color: Int? = null,
  @Field var alignment: String = "auto",
  @Field var writingDirection: String = "auto",
  @Field var numberOfLines: Int = 0,
  @Field var ellipsizeMode: String = "tail",
) : Record

private class LetterSpacingSpan(private val spacingPx: Float) : MetricAffectingSpan() {
  override fun updateDrawState(paint: TextPaint) = applySpacing(paint)
  override fun updateMeasureState(paint: TextPaint) = applySpacing(paint)

  private fun applySpacing(paint: TextPaint) {
    if (paint.textSize > 0f) paint.letterSpacing = spacingPx / paint.textSize
  }
}

class ExpoTextSelectableView(context: Context, appContext: AppContext) : ExpoView(context, appContext) {
  private val onSelectionChange by EventDispatcher()
  private val onMenuItemPress by EventDispatcher()
  private var previousSelection: Map<String, Any>? = null
  private var activeMode: ActionMode? = null
  private var visibleItems = emptyList<SelectableMenuItem>()
  private val hiddenSystemItems = mutableListOf<MenuItem>()

  private val textView: TextView = object : TextView(context) {
    override fun onSelectionChanged(selStart: Int, selEnd: Int) {
      super.onSelectionChanged(selStart, selEnd)
      if (isAttachedToWindow) reportSelection()
    }
  }

  var preserveSystemMenu = false
    set(value) {
      field = value
      activeMode?.finish()
    }

  var menuItems: List<SelectableMenuItem>? = null
    set(value) {
      field = value
      activeMode?.invalidate()
    }

  init {
    textView.includeFontPadding = false
    textView.setTextIsSelectable(true)
    textView.customSelectionActionModeCallback = object : ActionMode.Callback {
      override fun onCreateActionMode(mode: ActionMode, menu: Menu): Boolean {
        activeMode = mode
        return true
      }

      override fun onPrepareActionMode(mode: ActionMode, menu: Menu): Boolean {
        menu.removeGroup(CUSTOM_ITEM_GROUP)
        hiddenSystemItems.forEach { it.isVisible = true }
        hiddenSystemItems.clear()
        val items = menuItems ?: return false
        val length = selection()["length"] as Int
        val eligibleItems = items.filter {
          it.action.isNotEmpty() && length >= maxOf(1, it.minLength ?: 1) &&
            length <= (it.maxLength ?: Int.MAX_VALUE)
        }
        val requested = eligibleItems.filter { it.system }.map { it.action }.toSet()
        val matched = mutableSetOf<String>()
        if (!preserveSystemMenu) {
          for (index in 0 until menu.size()) {
            val item = menu.getItem(index)
            if (!item.isVisible) continue
            val action = systemAction(item)
            if (action != null && action in requested) {
              matched.add(action)
            } else {
              hiddenSystemItems.add(item)
              item.isVisible = false
            }
          }
        }
        visibleItems = eligibleItems.filter {
          !it.system || (!preserveSystemMenu && it.action !in matched &&
            (it.action == "copy" || it.action == "share"))
        }
        visibleItems.forEachIndexed { index, item ->
          menu.add(CUSTOM_ITEM_GROUP, CUSTOM_ITEM_START + index, 100 + index,
            item.title ?: item.action.replace('-', ' ').replaceFirstChar { it.titlecase() })
        }
        return true
      }

      override fun onActionItemClicked(mode: ActionMode, item: MenuItem): Boolean {
        if (menuItems == null) return false
        val action = visibleItems.getOrNull(item.itemId - CUSTOM_ITEM_START)?.action ?: return false
        val selected = selection()
        val text = selected["text"] as String
        if (text.isEmpty()) return true
        when (action) {
          "copy" -> context.getSystemService(ClipboardManager::class.java)
            .setPrimaryClip(ClipData.newPlainText("text", text))
          "share" -> {
            val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
            context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
          }
        }
        onMenuItemPress(selected + ("action" to action))
        mode.finish()
        return true
      }

      override fun onDestroyActionMode(mode: ActionMode) {
        activeMode = null
        hiddenSystemItems.clear()
        visibleItems = emptyList()
      }
    }
    addView(textView)
  }

  private val lookUpItemId by lazy { resources.getIdentifier("lookUpText", "id", "android") }

  private fun systemAction(item: MenuItem): String? {
    when (item.itemId) {
      android.R.id.copy -> return "copy"
      android.R.id.shareText -> return "share"
      android.R.id.selectAll -> return "select-all"
    }
    if (lookUpItemId != 0 && item.itemId == lookUpItemId) return "look-up"
    val intent = item.intent ?: return null
    if (intent.action == Intent.ACTION_WEB_SEARCH) return "search-web"
    if (intent.action != Intent.ACTION_PROCESS_TEXT) return null
    val target = intent.component ?: return null
    // Text processing entries are supplied by installed apps under their own component names.
    val activity = target.className.substringAfterLast('.').lowercase()
    return when {
      activity.contains("translate") -> "translate"
      activity.contains("readaloud") -> "read-aloud"
      activity.contains("lookup") || activity.contains("define") -> "look-up"
      activity.contains("websearch") || activity.contains("searchweb") -> "search-web"
      else -> when (item.title?.toString()?.trim()?.lowercase()) {
        "translate" -> "translate"
        "read aloud" -> "read-aloud"
        "look up" -> "look-up"
        "search web" -> "search-web"
        else -> null
      }
    }
  }

  private fun selection(): Map<String, Any> {
    val content = textView.text
    val start = minOf(textView.selectionStart, textView.selectionEnd).coerceIn(0, content.length)
    val end = maxOf(textView.selectionStart, textView.selectionEnd).coerceIn(start, content.length)
    val text = content.subSequence(start, end).toString()
    val boundaries = BreakIterator.getCharacterInstance().apply { setText(text) }
    var length = 0
    while (boundaries.next() != BreakIterator.DONE) length++
    return mapOf("text" to text, "start" to start, "end" to end, "length" to length)
  }

  private fun reportSelection() {
    val selected = selection()
    val active = selected.takeIf { it["length"] != 0 }
    if (active == previousSelection) return
    previousSelection = active
    onSelectionChange(selected)
    if (active != null && menuItems != null) activeMode?.invalidate()
  }

  fun setContent(content: SelectableContent) {
    if (content == previousContent) return
    previousContent = content
    val density = resources.displayMetrics.density
    textView.setTextSize(TypedValue.COMPLEX_UNIT_DIP, content.fontSize.toFloat())
    textView.setTextColor(content.color ?: defaultTextColor)
    textView.gravity = Gravity.TOP or when (content.alignment) {
      "left" -> Gravity.LEFT
      "right" -> Gravity.RIGHT
      "center" -> Gravity.CENTER_HORIZONTAL
      "end" -> Gravity.END
      else -> Gravity.START
    }
    textView.textDirection = when (content.writingDirection) {
      "ltr" -> TEXT_DIRECTION_LTR
      "rtl" -> TEXT_DIRECTION_RTL
      else -> TEXT_DIRECTION_FIRST_STRONG
    }
    textView.maxLines = if (content.numberOfLines > 0) content.numberOfLines else Int.MAX_VALUE
    textView.ellipsize = if (content.numberOfLines <= 0) null else when (content.ellipsizeMode) {
      "head" -> TextUtils.TruncateAt.START
      "middle" -> TextUtils.TruncateAt.MIDDLE
      "clip" -> null
      else -> TextUtils.TruncateAt.END
    }
    val lineHeight = content.lineHeight?.let { (it * density).toFloat() }
    textView.setLineSpacing(lineHeight?.minus(textView.paint.fontSpacing) ?: 0f, 1f)

    val attributed = SpannableStringBuilder()
    for (run in content.runs) {
      val start = attributed.length
      attributed.append(run.text)
      val end = attributed.length
      val flags = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
      run.fontFamily?.let { attributed.setSpan(TypefaceSpan(it), start, end, flags) }
      run.fontSize?.let { attributed.setSpan(AbsoluteSizeSpan((it * density).roundToInt()), start, end, flags) }
      run.letterSpacing?.let { attributed.setSpan(LetterSpacingSpan((it * density).toFloat()), start, end, flags) }
      run.color?.let { attributed.setSpan(ForegroundColorSpan(it), start, end, flags) }
      if (run.fontWeight == "bold" || (run.fontWeight?.toIntOrNull() ?: 0) >= 600) {
        attributed.setSpan(StyleSpan(Typeface.BOLD), start, end, flags)
      }
    }
    textView.text = attributed
  }

  private val defaultTextColor = textView.textColors.defaultColor
  private var previousContent: SelectableContent? = null

  override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
    textView.measure(widthMeasureSpec, heightMeasureSpec)
    setMeasuredDimension(textView.measuredWidth, textView.measuredHeight)
  }

  override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
    textView.layout(0, 0, right - left, bottom - top)
  }

  private companion object {
    const val CUSTOM_ITEM_GROUP = 0x10000
    const val CUSTOM_ITEM_START = 0x10000
  }
}

class ExpoTextSelectableModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("ExpoTextSelectable")
    View(ExpoTextSelectableView::class) {
      Events("onSelectionChange", "onMenuItemPress")
      Prop("preserveSystemMenu") { view: ExpoTextSelectableView, preserve: Boolean? ->
        view.preserveSystemMenu = preserve ?: false
      }
      Prop("menuItems") { view: ExpoTextSelectableView, items: List<SelectableMenuItem>? ->
        view.menuItems = items
      }
      Prop("content") { view: ExpoTextSelectableView, content: SelectableContent ->
        view.setContent(content)
      }
    }
  }
}
