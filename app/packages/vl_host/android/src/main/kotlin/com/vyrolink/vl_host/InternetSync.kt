package com.vyrolink.vl_host

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONArray
import org.json.JSONObject
import uniffi.vl_ffi.VlNode

/**
 * Background internet mailbox sync on Android (ADR-039). While the app is open,
 * lib/app/internet.dart syncs every 10 s; this keeps mail moving when it is
 * closed, through JobScheduler: about every 15 minutes (Android's minimum),
 * only with a network connection, and deferred by Android in deep sleep.
 * Same protocol as the Dart client. Nothing is logged.
 */
internal object InternetSync {
  const val ENABLED = "internet.enabled"
  /** Written by the app (lib/app/services.dart) so this side uses the same mailbox. */
  const val URL_SETTING = "internet.url"
  private const val JOB_ID = 39
  private const val BATCH = 64

  private fun nowSecs(): ULong = (System.currentTimeMillis() / 1000).toULong()

  private fun post(base: String, path: String, body: JSONObject): JSONObject {
    val c = URL(base.trimEnd('/') + path).openConnection() as HttpURLConnection
    try {
      // A free Render instance can take most of a minute to wake up.
      c.connectTimeout = 60_000
      c.readTimeout = 60_000
      c.requestMethod = "POST"
      c.doOutput = true
      c.setRequestProperty("content-type", "application/json")
      c.outputStream.use { it.write(body.toString().toByteArray()) }
      check(c.responseCode == 200) { "mailbox answered ${c.responseCode}" }
      return JSONObject(c.inputStream.bufferedReader().use { it.readText() })
    } finally {
      c.disconnect()
    }
  }

  // The wire format (app/test/vectors/mailbox_v1.json; same in lib/app/internet.dart).
  private fun b64(bytes: ByteArray) = java.util.Base64.getEncoder().encodeToString(bytes)
  internal fun putBody(envelopes: List<ByteArray>) = JSONObject().put("envelopes", JSONArray(envelopes.map(::b64)))
  internal fun getBody(tags: List<ByteArray>) = JSONObject().put("tags", JSONArray(tags.map(::b64)))
  internal fun envelopesIn(reply: JSONObject): List<ByteArray> {
    val a = reply.getJSONArray("envelopes")
    return List(a.length()) { java.util.Base64.getDecoder().decode(a.getString(it)) }
  }

  /** One round: upload what the mailbox lacks, then fetch my mail. True if new mail arrived. */
  @Synchronized
  fun run(node: VlNode): Boolean {
    val base = node.setting(URL_SETTING) ?: return false
    for (i in 0 until 4) {
      val out = node.internetOutbox(nowSecs())
      if (out.isEmpty()) break
      post(base, "/v1/put", putBody(out))
      node.internetUploaded(out, nowSecs())
      if (out.size < BATCH) break
    }
    val tags = node.internetTags()
    if (tags.isEmpty()) return false
    var fresh = false
    for (e in envelopesIn(post(base, "/v1/get", getBody(tags)))) {
      fresh = node.receiveInternet(e, nowSecs()) or fresh
    }
    return fresh
  }

  fun schedule(context: Context, on: Boolean) {
    val js = context.getSystemService(JobScheduler::class.java) ?: return
    if (!on) return js.cancel(JOB_ID)
    if (js.getPendingJob(JOB_ID) != null) return
    js.schedule(
      JobInfo.Builder(JOB_ID, ComponentName(context, InternetSyncJob::class.java))
        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
        .setPeriodic(15 * 60 * 1000L)
        .setPersisted(true)
        .build(),
    )
  }
}

/** Runs [InternetSync] in the background; the app's own loop covers the foreground. */
class InternetSyncJob : JobService() {
  override fun onStartJob(params: JobParameters): Boolean {
    if (VlHostPlugin.inForeground) return false
    Thread {
      var retry = false
      try {
        val host = NodeHost.shared(applicationContext)
        host.openIfProvisioned()
        val node = host.node
        if (node == null || !node.hasIdentity() || node.setting(InternetSync.ENABLED) != "1") {
          InternetSync.schedule(applicationContext, false)
        } else {
          val before = Notifier.audibleUnread(node)
          if (InternetSync.run(node)) {
            host.relay?.notifyDataChanged()
            // Only for new messages outside muted chats.
            if (!VlHostPlugin.inForeground && Notifier.audibleUnread(node) > before) {
              Notifier.newMessage(applicationContext, node)
            }
          }
        }
      } catch (e: Exception) {
        retry = true // offline or the mailbox is asleep: Android retries with backoff
      }
      jobFinished(params, retry)
    }.start()
    return true
  }

  override fun onStopJob(params: JobParameters): Boolean = true
}
