package io.github.nagy135.quicktranslator

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.edit
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import java.io.IOException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val history by lazy { HistoryStore.get(applicationContext) }
    private val translator by viewModels<Translator> {
        viewModelFactory { initializer { Translator(history::write) } }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val prefs = getSharedPreferences("server", MODE_PRIVATE)
        if (savedInstanceState == null) {
            val shared = if (intent.action == Intent.ACTION_SEND)
                intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() else null
            val mode = Mode.entries.find { it.id == prefs.getString("mode", "") } ?: Mode.DE_EN
            translator.edit(shared.orEmpty(), mode, prefs.getBoolean("prettify", false))
        }
        setContent {
            var server by remember {
                mutableStateOf(Server(prefs.getString("url", Server.DEFAULT_URL)!!, prefs.getString("token", "")!!))
            }
            var settings by remember { mutableStateOf(!server.valid()) }
            val dark = isSystemInDarkTheme()
            val scheme = if (dark) darkColorScheme(
                primary = Color(0xFF61A9FF), surface = Color(0xFF303135),
                onSurface = Color(0xFFFAFAFA), onSurfaceVariant = Color(0xFFC1C2C8)
            ) else lightColorScheme(
                primary = Color(0xFF006DE0), surface = Color(0xFFF9FAFD),
                onSurface = Color(0xFF17191E), onSurfaceVariant = Color(0xFF62666C)
            )
            MaterialTheme(colorScheme = scheme) {
                val dismiss = {
                    translator.saveDraft()
                    translator.edit("")
                    finish()
                }
                BackHandler(enabled = !settings, onBack = dismiss)
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
                    Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = if (dark) .32f else .17f))
                        .clickable(remember { MutableInteractionSource() }, indication = null,
                            onClickLabel = "Dismiss", onClick = dismiss))
                    TranslatorPanel(translator, server, history, settings) {
                        translator.edit()
                        settings = true
                    }
                }
                if (settings) ServerDialog(server, { settings = false }) {
                    prefs.edit { putString("url", it.address).putString("token", it.token) }
                    server = it
                    settings = false
                }
                LaunchedEffect(translator.mode, translator.prettify) {
                    prefs.edit {
                        putString("mode", translator.mode.id)
                        putBoolean("prettify", translator.prettify)
                    }
                }
            }
        }
    }

    override fun onStop() {
        if (!isChangingConfigurations) {
            translator.saveDraft()
            if (translator.busy) translator.edit()
        }
        super.onStop()
    }
}

@Composable
private fun TranslatorPanel(model: Translator, server: Server, history: HistoryStore, settings: Boolean, configure: () -> Unit) {
    val clipboard = LocalContext.current.getSystemService(ClipboardManager::class.java)!!
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val focus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val colors = MaterialTheme.colorScheme
    val textStyle = MaterialTheme.typography.bodyLarge.copy(fontSize = 18.sp, lineHeight = 24.sp)
    var showHistory by remember { mutableStateOf(false) }
    val writeFailed by history.writeFailed.collectAsState()
    BackHandler(enabled = showHistory && !settings) { showHistory = false }
    var copied by remember(model.result) { mutableStateOf(false) }
    fun copy() {
        clipboard.setPrimaryClip(ClipData.newPlainText("Quick Translator", model.result))
        model.copied()
        copied = true
    }
    LaunchedEffect(settings, lifecycle, showHistory) {
        if (showHistory) {
            keyboard?.hide()
        } else if (!settings && lifecycle == Lifecycle.State.RESUMED) {
            focus.requestFocus()
            keyboard?.show()
        }
    }
    LaunchedEffect(model.pendingCopy, lifecycle) {
        if (model.pendingCopy && lifecycle == Lifecycle.State.RESUMED) copy()
    }
    LaunchedEffect(copied) {
        if (copied) {
            delay(1500)
            copied = false
        }
    }

    Surface(
        modifier = Modifier.safeDrawingPadding().imePadding().padding(horizontal = 10.dp, vertical = 14.dp)
            .widthIn(max = 590.dp).fillMaxWidth(),
        shape = RoundedCornerShape(19.dp),
        shadowElevation = 9.dp,
        border = BorderStroke(1.dp, colors.onSurface.copy(alpha = .13f)),
        contentColor = colors.onSurface,
        color = colors.surface.copy(alpha = .96f)
    ) {
        Column {
            if (showHistory) {
                HistoryDrawer(history, Modifier.weight(1f, fill = false).heightIn(max = 510.dp),
                    close = { showHistory = false },
                    restore = {
                        model.restore(it)
                        copied = false
                        showHistory = false
                    })
                HorizontalDivider()
            }
            Column(Modifier.verticalScroll(rememberScrollState())) {
                if (writeFailed) Text("Couldn’t update history. Check available storage.",
                    Modifier.padding(12.dp), color = colors.error)
                Row(Modifier.padding(start = 16.dp, end = 3.dp).heightIn(min = 62.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.bubble), null, Modifier.size(23.dp), colors.onSurfaceVariant)
                    BasicTextField(
                        value = model.text, onValueChange = { model.edit(it) },
                        modifier = Modifier.weight(1f).padding(start = 10.dp).focusRequester(focus),
                        textStyle = textStyle.copy(color = colors.onSurface),
                        cursorBrush = SolidColor(colors.primary), maxLines = if (showHistory) 1 else 7,
                        decorationBox = { field ->
                            Box(Modifier.padding(vertical = 16.dp)) {
                                if (model.text.isEmpty()) Text("Type or paste text", style = textStyle,
                                    color = colors.onSurfaceVariant)
                                field()
                            }
                        }
                    )
                    IconButton(onClick = { showHistory = !showHistory }) {
                        Icon(painterResource(R.drawable.history), "History", Modifier.size(22.dp),
                            if (showHistory) colors.primary else colors.onSurfaceVariant)
                    }
                    IconButton(onClick = configure) {
                        Icon(Icons.Default.Settings, "Server settings", Modifier.size(19.dp), colors.onSurfaceVariant)
                    }
                }
                if (!showHistory && model.result.isNotEmpty()) {
                    Row(Modifier.fillMaxWidth().padding(start = 7.dp, end = 7.dp, bottom = 7.dp)
                        .background(Color(0xFF007AFF).copy(alpha = .17f), RoundedCornerShape(11.dp))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("↳", Modifier.padding(top = 8.dp), color = colors.primary, fontSize = 21.sp)
                        SelectionContainer(Modifier.weight(1f).heightIn(max = 220.dp)
                            .verticalScroll(rememberScrollState()).padding(vertical = 12.dp)) {
                            Text(remember(model.result) { model.displayResult() }, style = textStyle)
                        }
                        Button(onClick = ::copy, shape = RoundedCornerShape(9.dp),
                            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFF006FE5), contentColor = Color.White),
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp)) {
                            if (copied) Icon(Icons.Default.Check, null, Modifier.size(16.dp))
                            else Icon(painterResource(R.drawable.copy), null, Modifier.size(16.dp))
                            Spacer(Modifier.width(4.dp))
                            Text(if (copied) "Copied" else "Copy", fontSize = 13.sp)
                        }
                    }
                }
                model.error?.let { Text(it, Modifier.padding(start = 16.dp, end = 16.dp, bottom = 10.dp),
                    color = colors.error, fontSize = 14.sp) }
                HorizontalDivider(color = colors.onSurface.copy(alpha = .14f))
                Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                    PanelAction(model.mode.label, { model.edit(direction = model.mode.next()) }) {
                        if (model.mode == Mode.FIX) Icon(Icons.Default.Build, null, Modifier.size(14.dp))
                    }
                    PanelAction("Prettify", { model.edit(polish = !model.prettify) }, checked = model.prettify) {
                        Box(Modifier.size(31.dp, 18.dp).background(
                            if (model.prettify) Color(0xFF30B95D) else colors.onSurface.copy(alpha = .25f),
                            RoundedCornerShape(10.dp)).padding(2.dp),
                            contentAlignment = if (model.prettify) Alignment.CenterEnd else Alignment.CenterStart) {
                            Box(Modifier.size(14.dp).background(Color.White, RoundedCornerShape(8.dp)))
                        }
                    }
                    PanelAction(when {
                        model.busy -> "Cancel"
                        !server.valid() -> "Connect"
                        else -> model.mode.action
                    }, {
                        when {
                            model.busy -> model.edit()
                            !server.valid() -> configure()
                            else -> {
                                showHistory = false
                                model.submit(server)
                            }
                        }
                    }, enabled = !server.valid() || model.text.isNotBlank()) {
                        if (model.busy) CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 2.dp)
                    }
                }
            }
        }
    }
}

@Composable
private fun PanelAction(label: String, onClick: () -> Unit, enabled: Boolean = true,
    checked: Boolean? = null, trailing: @Composable () -> Unit) {
    val role = if (checked == null) Role.Button else Role.Switch
    Row(Modifier.clip(RoundedCornerShape(10.dp))
        .semantics { if (checked != null) toggleableState = ToggleableState(checked) }
        .clickable(enabled, role = role, onClick = onClick)
        .heightIn(min = 48.dp).padding(horizontal = 9.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontWeight = FontWeight.Medium, fontSize = 13.sp,
            color = MaterialTheme.colorScheme.onSurface.copy(alpha = if (enabled) 1f else .42f))
        trailing()
    }
}

@Composable
private fun ServerDialog(server: Server, close: () -> Unit, save: (Server) -> Unit) {
    var url by remember { mutableStateOf(server.address) }
    var token by remember { mutableStateOf(server.token) }
    var checking by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = close,
        containerColor = MaterialTheme.colorScheme.surface,
        title = { Text("Server settings") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Turn on Tailscale and paste your access token. Connecting checks the server without sending your draft.")
                OutlinedTextField(
                    url, {
                        if (url == server.address && it != url) token = ""
                        url = it
                        error = null
                    }, enabled = !checking, singleLine = true,
                    label = { Text("Server URL") }, placeholder = { Text("https://…") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri)
                )
                OutlinedTextField(
                    token, { token = it; error = null }, enabled = !checking, singleLine = true,
                    label = { Text("Access token") }, visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password)
                )
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            Button(enabled = !checking, onClick = {
                val candidate = Server(url.trim().trimEnd('/'), token.trim())
                if (!candidate.valid()) {
                    error = "Enter an HTTPS server URL and an access token."
                } else {
                    checking = true
                    scope.launch {
                        try {
                            candidate.check()
                            save(candidate)
                        } catch (e: IOException) {
                            error = e.userMessage()
                            checking = false
                        }
                    }
                }
            }) { Text(if (checking) "Connecting…" else "Connect") }
        },
        dismissButton = { TextButton(onClick = close) { Text("Cancel") } }
    )
}
