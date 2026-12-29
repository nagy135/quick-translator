package io.github.nagy135.quicktranslator

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextDecoration

fun Translator.displayResult() =
    if (mode == Mode.FIX) highlight(text, result) else AnnotatedString(result)

// Trace a longest common subsequence of words. Keep large pastes plain, like the Mac app.
internal fun highlight(original: String, corrected: String): AnnotatedString {
    val word = Regex("""\S+""")
    val before = word.findAll(original).take(1001).map { it.value }.toList()
    val after = word.findAll(corrected).take(1001).toList()
    if (before.size + after.size > 1000) return AnnotatedString(corrected)

    val lengths = Array(before.size + 1) { IntArray(after.size + 1) }
    for (i in before.indices) {
        for (j in after.indices) {
            lengths[i + 1][j + 1] = if (before[i] == after[j].value) lengths[i][j] + 1
                else maxOf(lengths[i][j + 1], lengths[i + 1][j])
        }
    }
    return buildAnnotatedString {
        append(corrected)
        val underline = SpanStyle(textDecoration = TextDecoration.Underline)
        var i = before.size
        var j = after.size
        while (j > 0) {
            when {
                i > 0 && before[i - 1] == after[j - 1].value -> {
                    i--
                    j--
                }
                i > 0 && lengths[i - 1][j] > lengths[i][j - 1] -> i--
                else -> {
                    val range = after[--j].range
                    addStyle(underline, range.first, range.last + 1)
                }
            }
        }
    }
}
