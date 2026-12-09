package app.withlogos.reader

import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import android.content.Context
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.time.LocalDate

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ReaderActivityTest {
    private fun all(view: View): Sequence<View> = sequence {
        yield(view)
        if (view is ViewGroup) for (index in 0 until view.childCount) yieldAll(all(view.getChildAt(index)))
    }
    private fun ReaderActivity.text(value: String) = all(window.decorView).first { it.contentDescription == value || (it is TextView && it.text.toString() == value) }

    @Test fun introductoryAccountPromptComesAfterPrivacyAndCheckInStaysLocal() {
        val controller = Robolectric.buildActivity(ReaderActivity::class.java).setup()
        val app = controller.get()
        app.text("Meet Logos."); app.text("Continue").performClick()
        app.text("Christian encouragement").performClick(); app.text("Continue").performClick()
        app.text("Your privacy."); app.text("Finish introduction").performClick()
        app.text("Continue with email"); app.text("Continue as guest").performClick()
        app.text("Check in").performClick(); app.text("A moment for prayer")
        app.text("Choose a feeling").performClick()
        val dialog = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog()
        dialog.listView.performItemClick(null, 0, 0)
        app.text("Save check-in").performClick()
        app.text("1 day"); app.text("Check in").performClick()
        app.text("Delete check-in").performClick(); app.text("Done").performClick()
        app.text("0 days")
        controller.pause().stop().destroy()
    }
    @Test fun offlineNavigationSurvivesRelaunch() {
        val context = RuntimeEnvironment.getApplication()
        context.getSharedPreferences("logos", Context.MODE_PRIVATE).edit().putBoolean("introduced", true).putBoolean("offline", true).commit()
        val first = Robolectric.buildActivity(ReaderActivity::class.java).setup()
        first.get().text("Read").performClick(); first.get().text("Next verse").performClick()
        first.pause().stop().destroy()
        val second = Robolectric.buildActivity(ReaderActivity::class.java).setup()
        second.get().text("Continue reading · Psalm 23:2").performClick()
        second.get().text("Psalm 23:2 · KJV")
        second.pause().stop().destroy()
    }
    @Test fun protectionShowsStatusBeforeSetupAndAdvancedControls() {
        val controller = Robolectric.buildActivity(ReaderActivity::class.java).setup()
        val app = controller.get()
        app.show(Page.PROTECTION)
        app.text("Filter is off")
        assertFalse(all(app.window.decorView).any { it is TextView && it.text == "Remove filter" })
        app.text("Set up website filter").performClick()
        assertEquals(Page.FILTER, app.page)
        app.text("Always-on VPN settings")
        app.text("Set up a partner PIN")
        app.text("Dashboard connection").performClick()
        app.onBackPressed()
        assertEquals(Page.FILTER, app.page)
        app.onBackPressed()
        app.text("App and website shield").performClick()
        assertEquals(Page.SHIELD, app.page)
        app.text("Enable app pause")
        app.onBackPressed()
        app.text("Accountability partner").performClick()
        assertEquals(Page.PARTNERS, app.page)
        controller.pause().stop().destroy()
    }

    @Test fun yesterdayStillCountsAcrossTheMonthBoundary() {
        assertEquals(2, streak(setOf("2026-10-30", "2026-10-31"), LocalDate.parse("2026-11-01")))
    }
    @Test fun dnsReplyReturnsToTheAskingPortWithAValidIpChecksum() {
        val packet = ByteArray(40)
        packet[0] = 0x45
        packet[3] = 40
        packet[9] = 17
        byteArrayOf(10, 0, 0, 7, 192.toByte(), 0, 2, 2).copyInto(packet, 12)
        packet[20] = 0x11
        packet[21] = 0x22
        packet[23] = 53
        packet[25] = 20
        val query = requireNotNull(DnsPacket.query(packet))
        val response = DnsPacket.response(packet, DnsPacket.failure(query))
        assertArrayEquals(packet.copyOfRange(16, 20), response.copyOfRange(12, 16))
        assertArrayEquals(packet.copyOfRange(12, 16), response.copyOfRange(16, 20))
        assertArrayEquals(byteArrayOf(0, 53, 0x11, 0x22), response.copyOfRange(20, 24))
        var checksum = (0 until 20 step 2).sumOf { (response[it].toInt() and 255) * 256 + (response[it+1].toInt() and 255) }
        while (checksum > 65535) checksum = (checksum and 65535) + (checksum ushr 16)
        assertEquals(65535, checksum)
        assertEquals(2, response[31].toInt() and 15)
        packet[6] = 0x20
        assertNull(DnsPacket.query(packet))
    }
    @org.robolectric.annotation.Implements(android.net.VpnService.Builder::class)
    class UnavailableVpnBuilder {
        @Suppress("UNUSED_PARAMETER")
        @org.robolectric.annotation.Implementation
        fun setSession(label: String): android.net.VpnService.Builder =
            throw IllegalStateException("Android cannot establish a VPN right now")
    }

    @Config(shadows = [UnavailableVpnBuilder::class])
    @Test fun temporaryTunnelStartupFailureRetainsTheChosenFilterForRetry() {
        val controller = Robolectric.buildService(DnsTunnel::class.java).create()
        val service = controller.get()
        val prefs = service.getSharedPreferences("logos", 0)
        prefs.edit().putString("dnsMode", "family").commit()
        org.robolectric.shadows.ShadowVpnService.setPrepareResult(null)
        try {
            assertEquals(android.app.Service.START_STICKY, service.onStartCommand(null, 0, 1))
            assertFalse(DnsTunnel.running)
            assertEquals("family", prefs.getString("dnsMode", null))
            org.robolectric.shadows.ShadowVpnService.setPrepareResult(android.content.Intent())
            org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idleFor(java.time.Duration.ofSeconds(3))
            assertFalse(prefs.contains("dnsMode"))
        } finally { controller.destroy() }
    }

    @Test fun expiredAccountUsesFamilyResolverOnTheNextQuery() {
        val url = java.net.URL("https://example.test/installation")
        val choice = ResolverChoice(url, 100)
        assertSame(url, choice.endpoint(99))
        assertEquals(familyDns, choice.endpoint(100).toString())
        assertEquals(familyDns, ResolverChoice(null).endpoint(99).toString())
    }

    @Test fun protectionChecksDistinguishDisabledSettingsFromRestartingDns() {
        assertEquals("on", ProtectionCheckIn.status(true, true, false, false))
        assertEquals("off", ProtectionCheckIn.status(true, true, true, false))
        assertEquals("on", ProtectionCheckIn.status(true, true, true, true))
        assertEquals("off", ProtectionCheckIn.status(false, false, false, false))
        assertNull(ProtectionCheckIn.status(true, false, false, false))
    }

    @Test fun shieldMatchesOnlyChosenDomainsAndTheirSubdomains() {
        fun query(name: String) = byteArrayOf(0, 7, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0) +
            name.split('.').flatMap { listOf(it.length.toByte()) + it.toByteArray().toList() }.toByteArray() + byteArrayOf(0, 0, 1, 0, 1)
        val sites = setOf("example.org")
        val reply = DnsPacket.localDenial(query("a.example.org"), sites)!!
        assertEquals(3, reply[3].toInt() and 15)
        assertEquals(7, reply[1].toInt())
        assertNull(DnsPacket.localDenial(query("notexample.org"), sites))
        assertNull(DnsPacket.localDenial(query("example.org.invalid"), sites))
        assertNull(DnsPacket.query(ByteArray(40)))
    }
}
