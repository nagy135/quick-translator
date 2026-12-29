package io.github.nagy135.quicktranslator

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.io.IOException
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

class Translator : ViewModel() {
    var text by mutableStateOf("")
        private set
    var mode by mutableStateOf(Mode.DE_EN)
        private set
    var prettify by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    var result by mutableStateOf("")
        private set
    var error by mutableStateOf<String?>(null)
        private set
    var pendingCopy by mutableStateOf(false)
        private set

    private var request: Job? = null

    fun edit(draft: String = text, direction: Mode = mode, polish: Boolean = prettify) {
        request?.cancel()
        busy = false
        error = null
        result = ""
        pendingCopy = false
        text = draft
        mode = direction
        prettify = polish
    }

    fun submit(server: Server) {
        if (busy || text.isBlank()) return
        edit()
        busy = true
        request = viewModelScope.launch {
            try {
                val answer = server.translate(text, mode, prettify)
                ensureActive()
                result = answer
                pendingCopy = true
            } catch (e: IOException) {
                ensureActive()
                error = e.userMessage()
            }
            busy = false
        }
    }

    fun copied() {
        pendingCopy = false
    }
}
