package io.github.nagy135.quicktranslator

import android.content.ClipData
import android.content.ClipboardManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.delay

@Composable
fun HistoryDrawer(
    history: HistoryStore, modifier: Modifier, close: () -> Unit, restore: (HistoryEntry) -> Unit
) {
    val entries by history.entries.collectAsStateWithLifecycle(initialValue = emptyList())
    var search by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    val filtered = remember(query, entries) {
        if (query.isBlank()) entries else entries.filter { it.matches(query.trim()) }
    }
    var deleting by remember { mutableStateOf<HistoryEntry?>(null) }
    var clearing by remember { mutableStateOf(false) }
    val colors = MaterialTheme.colorScheme
    val list = rememberLazyListState()
    LaunchedEffect(query) { list.scrollToItem(0) }

    Column(modifier.fillMaxWidth().background(colors.surface)) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically) {
            if (search) {
                val focus = remember { FocusRequester() }
                LaunchedEffect(Unit) { focus.requestFocus() }
                BasicTextField(query, { query = it }, Modifier.weight(1f).focusRequester(focus),
                    singleLine = true, cursorBrush = SolidColor(colors.primary),
                    textStyle = MaterialTheme.typography.bodyLarge.copy(color = colors.onSurface),
                    decorationBox = { field ->
                        if (query.isEmpty()) Text("Search history", color = colors.onSurfaceVariant)
                        field()
                    })
            } else {
                Text("History", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                Text("On this device", modifier = Modifier.weight(1f).padding(start = 8.dp),
                    fontSize = 12.sp, color = colors.onSurfaceVariant)
                IconButton(onClick = { search = true }) { Icon(Icons.Default.Search, "Search history") }
                IconButton(onClick = { clearing = true }, enabled = entries.isNotEmpty()) {
                    Icon(Icons.Default.Delete, "Clear history", Modifier.size(19.dp))
                }
            }
            IconButton(onClick = {
                if (search) { query = ""; search = false } else close()
            }) { Icon(Icons.Default.Close, if (search) "Close search" else "Close history") }
        }
        HorizontalDivider()
        LazyColumn(state = list, modifier = Modifier.fillMaxWidth().weight(1f)) {
            if (filtered.isEmpty()) item {
                Text(if (query.isBlank()) "Your translations and drafts will appear here." else "No matches",
                    Modifier.padding(18.dp), color = colors.onSurfaceVariant)
            }
            items(filtered, key = { it.id }) { entry ->
                HistoryRow(entry, { restore(entry) }, { deleting = entry })
                HorizontalDivider()
            }
        }
    }

    val target = deleting
    if (clearing || target != null) {
        val dismiss = { deleting = null; clearing = false }
        AlertDialog(
            onDismissRequest = dismiss,
            containerColor = colors.surface,
            title = { Text(if (clearing) "Clear all history?" else "Delete this entry?") },
            text = { Text(if (clearing) "This removes all saved translations and drafts from this device."
                else "This removes the saved entry from this device.") },
            dismissButton = { TextButton(onClick = dismiss) { Text("Cancel") } },
            confirmButton = {
                TextButton(onClick = {
                    history.write { if (target == null) clear() else delete(target) }
                    dismiss()
                }) { Text(if (clearing) "Clear all" else "Delete", color = colors.error) }
            }
        )
    }
}

@Composable
private fun HistoryRow(entry: HistoryEntry, restore: () -> Unit, delete: () -> Unit) {
    val date = Instant.ofEpochMilli(entry.created).atZone(ZoneId.systemDefault())
    val format = when {
        date.toLocalDate() == LocalDate.now() -> "HH:mm"
        date.year == LocalDate.now().year -> "MMM d, HH:mm"
        else -> "MMM d, yyyy"
    }
    val colors = MaterialTheme.colorScheme
    Column(Modifier.fillMaxWidth().padding(start = 8.dp, end = 8.dp, bottom = 10.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(entry.mode.label, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                    if (entry.mode == Mode.FIX) Icon(Icons.Default.Build, "Fix German",
                        Modifier.padding(start = 4.dp).size(14.dp))
                }
                val details = listOfNotNull(date.format(DateTimeFormatter.ofPattern(format)),
                    "Prettify".takeIf { entry.prettify }, "Draft".takeIf { entry.result == null })
                Text(details.joinToString(" · "), fontSize = 12.sp, lineHeight = 16.sp,
                    color = colors.onSurfaceVariant)
            }
            TextButton(onClick = restore) { Text("↶  Restore") }
            IconButton(onClick = delete) {
                Icon(Icons.Default.Delete, "Delete entry", Modifier.size(17.dp), colors.onSurfaceVariant)
            }
        }
        HistoryText(entry.text, result = false)
        entry.result?.let { answer ->
            HistoryText(answer, result = true, compare = entry.text.takeIf { entry.mode == Mode.FIX })
        }
    }
}

@Composable
private fun HistoryText(value: String, result: Boolean, compare: String? = null) {
    val clipboard = LocalContext.current.getSystemService(ClipboardManager::class.java)!!
    val colors = MaterialTheme.colorScheme
    var copied by remember(value) { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied) { delay(1500); copied = false } }
    val display = remember(value, compare) {
        if (compare == null) AnnotatedString(value) else highlight(compare, value)
    }
    val label = if (result) "Copy result" else "Copy original"
    Row(Modifier.fillMaxWidth().padding(start = if (result) 12.dp else 0.dp)
        .background(if (result) Color(0xFF007AFF).copy(alpha = .15f) else Color.Transparent,
            RoundedCornerShape(10.dp)).padding(start = 9.dp), verticalAlignment = Alignment.CenterVertically) {
        if (result) Text("↳", Modifier.padding(end = 7.dp), color = colors.primary, fontSize = 18.sp)
        Text(display, Modifier.weight(1f).padding(vertical = 8.dp), fontSize = 16.sp, lineHeight = 21.sp,
            maxLines = 5, overflow = TextOverflow.Ellipsis)
        IconButton(onClick = {
            clipboard.setPrimaryClip(ClipData.newPlainText("Quick Translator", value))
            copied = true
        }) {
            if (copied) Icon(Icons.Default.Check, "Copied", Modifier.size(18.dp), colors.primary)
            else Icon(painterResource(R.drawable.copy), label, Modifier.size(18.dp),
                if (result) colors.primary else colors.onSurfaceVariant)
        }
    }
}
