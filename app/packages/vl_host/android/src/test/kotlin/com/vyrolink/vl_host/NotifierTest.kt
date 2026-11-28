package com.vyrolink.vl_host

import kotlin.test.Test
import kotlin.test.assertEquals

/** Muted chats are stored by the app as `idKey` (lowercase hex); the host must spell ids the same way. */
class NotifierTest {
  @Test
  fun hexMatchesTheAppsIdKey() {
    val id = byteArrayOf(0, 15, 16, 127, -128, -1)
    assertEquals("000f107f80ff", Notifier.hex(id))
  }
}
