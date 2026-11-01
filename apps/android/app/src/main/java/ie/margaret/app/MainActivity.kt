package ie.margaret.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

// Local emulator client. Production auth, voice and offline uploads remain release gates.
private suspend fun request(
    path: String,
    body: JSONObject? = null,
): String =
    withContext(Dispatchers.IO) {
        val connection = URL("http://10.0.2.2:8787/api/$path").openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10000
            connection.readTimeout = 15000
            if (body != null) {
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write(body.toString().toByteArray()) }
            }
            val status = connection.responseCode
            val result =
                (if (status in 200..299) connection.inputStream else connection.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            if (status !in 200..299) throw IllegalStateException(JSONObject(result).optString("error", "Could not complete the request"))
            result
        } finally {
            connection.disconnect()
        }
    }

private data class Job(
    val id: String,
    val title: String,
    val customer: String,
    val site: String,
    val status: String,
)

private fun jobs(json: String): List<Job> {
    val rows = JSONObject(json).getJSONArray("jobs")
    return (0 until rows.length()).map { i ->
        rows.getJSONObject(i).let {
            Job(it.getString("id"), it.getString("title"), it.getString("customer"), it.getString("site"), it.getString("status"))
        }
    }
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { MaterialTheme(colorScheme = lightColorScheme(primary = Color(0xFF285B43))) { Margaret() } }
    }
}

@Composable private fun Margaret() {
    val scope = rememberCoroutineScope()
    var rows by remember { mutableStateOf(emptyList<Job>()) }
    var error by remember { mutableStateOf<String?>(null) }
    var selected by remember { mutableStateOf<Job?>(null) }
    var creating by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(false) }

    fun refresh() {
        scope.launch {
            loading = true
            error = null
            try {
                rows = jobs(request("bootstrap"))
            } catch (e: Exception) {
                error =
                    e.message
            }
            loading = false
        }
    }
    LaunchedEffect(Unit) { refresh() }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Margaret.", style = MaterialTheme.typography.headlineLarge)
            Text("Local development workspace. Email, accounting and voice are not connected.", style = MaterialTheme.typography.bodySmall)
            error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            when {
                creating -> {
                    EnquiryForm(onCancel = { creating = false }, onSave = { customer, title, site ->
                        scope.launch {
                            loading = true
                            try {
                                request(
                                    "jobs",
                                    JSONObject()
                                        .put("customer", customer)
                                        .put("title", title)
                                        .put("site", site)
                                        .put("trade", "painting"),
                                )
                                creating =
                                    false
                                refresh()
                            } catch (e: Exception) {
                                error = e.message
                            }
                            loading = false
                        }
                    }, busy = loading)
                }

                selected != null -> {
                    selected?.let { job -> JobNotebook(job, onBack = { selected = null }) }
                }

                else -> {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Button(onClick = { creating = true }) { Text("New enquiry") }
                        TextButton(onClick = { refresh() }, enabled = !loading) { Text("Refresh") }
                    }
                    if (loading) LinearProgressIndicator(Modifier.fillMaxWidth())
                    if (rows.isEmpty() && !loading) Text("Start with the next job. Add an enquiry to keep the details together.")
                    LazyColumn {
                        items(rows, key = { it.id }) { job ->
                            TextButton(onClick = { selected = job }, modifier = Modifier.fillMaxWidth()) {
                                Column(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
                                    Text(job.title, style = MaterialTheme.typography.titleMedium)
                                    Text(job.customer)
                                    Text(job.status.replace('_', ' '), style = MaterialTheme.typography.bodySmall)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable private fun EnquiryForm(
    onCancel: () -> Unit,
    onSave: (String, String, String) -> Unit,
    busy: Boolean,
) {
    var customer by remember { mutableStateOf("") }
    var title by remember { mutableStateOf("") }
    var site by remember { mutableStateOf("") }
    OutlinedTextField(customer, { customer = it }, label = { Text("Customer") }, modifier = Modifier.fillMaxWidth())
    OutlinedTextField(title, { title = it }, label = { Text("Work requested") }, modifier = Modifier.fillMaxWidth())
    OutlinedTextField(site, { site = it }, label = { Text("Site address") }, modifier = Modifier.fillMaxWidth())
    Row {
        Button(onClick = {
            onSave(customer, title, site)
        }, enabled = !busy && customer.isNotBlank() && title.isNotBlank()) { Text("Save enquiry") }
        TextButton(onClick = onCancel) { Text("Cancel") }
    }
}

@Composable private fun JobNotebook(
    job: Job,
    onBack: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var notes by remember { mutableStateOf(emptyList<String>()) }
    var text by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }

    suspend fun load() {
        val rows: JSONArray = JSONObject(request("jobs/${job.id}")).getJSONArray("notes")
        notes =
            (0 until rows.length()).map { rows.getJSONObject(it).getString("body") }
    }
    LaunchedEffect(job.id) {
        try {
            load()
        } catch (e: Exception) {
            error = e.message
        }
    }
    TextButton(onClick = onBack) { Text("Back to jobs") }
    Text(job.title, style = MaterialTheme.typography.titleLarge)
    Text("${job.customer} · ${job.site}")
    error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    LazyColumn(Modifier.heightIn(max = 220.dp)) { items(notes) { Text(it, modifier = Modifier.padding(vertical = 10.dp)) } }
    OutlinedTextField(text, { text = it }, label = { Text("Site note") }, modifier = Modifier.fillMaxWidth(), minLines = 3)
    Button(onClick = {
        scope.launch {
            saving = true
            try {
                request("jobs/${job.id}/notes", JSONObject().put("text", text))
                text = ""
                load()
            } catch (
                e: Exception,
            ) {
                error =
                    e.message
            }
            saving = false
        }
    }, enabled = text.isNotBlank() && !saving) { Text("Save note") }
    Text(
        "Quote approvals are in the web workspace. Voice and offline uploads are not implemented in this native foundation.",
        style = MaterialTheme.typography.bodySmall,
    )
}
