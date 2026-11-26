package com.vyrolink.vl_host

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import org.json.JSONObject

/** Issue #22: same vectors as app/test/mailbox_vectors_test.dart, so the Dart and Kotlin copies agree. */
class InternetSyncTest {
  private val v = JSONObject(File("../../../test/vectors/mailbox_v1.json").readText())

  private fun hex(key: String): List<ByteArray> {
    val a = v.getJSONArray(key)
    return List(a.length()) { i -> a.getString(i).chunked(2).map { it.toInt(16).toByte() }.toByteArray() }
  }

  @Test
  fun bodiesMatchVectors() {
    assertEquals(v.getJSONObject("put_body").toString(), InternetSync.putBody(hex("envelopes_hex")).toString())
    assertEquals(v.getJSONObject("get_body").toString(), InternetSync.getBody(hex("tags_hex")).toString())
  }

  @Test
  fun replyDecodesToVectors() {
    val got = InternetSync.envelopesIn(v.getJSONObject("get_response")).map { it.toList() }
    assertEquals(hex("received_hex").map { it.toList() }, got)
  }
}
