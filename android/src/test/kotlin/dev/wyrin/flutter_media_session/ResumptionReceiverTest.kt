package dev.wyrin.flutter_media_session

import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

internal class ResumptionReceiverTest {
    @Test
    fun `saving an item turns the receiver on`() {
        assertEquals(COMPONENT_ENABLED_STATE_ENABLED, ResumptionReceiver.stateToWrite(COMPONENT_ENABLED_STATE_DEFAULT, hasResumptionItem = true))
        assertEquals(COMPONENT_ENABLED_STATE_ENABLED, ResumptionReceiver.stateToWrite(COMPONENT_ENABLED_STATE_DISABLED, hasResumptionItem = true))
    }

    @Test
    fun `clearing the item turns the receiver off`() {
        assertEquals(COMPONENT_ENABLED_STATE_DISABLED, ResumptionReceiver.stateToWrite(COMPONENT_ENABLED_STATE_ENABLED, hasResumptionItem = false))
    }

    @Test
    fun `nothing is written when the state already matches`() {
        assertNull(ResumptionReceiver.stateToWrite(COMPONENT_ENABLED_STATE_DEFAULT, hasResumptionItem = false))
        assertNull(ResumptionReceiver.stateToWrite(COMPONENT_ENABLED_STATE_DISABLED, hasResumptionItem = false))
        assertNull(ResumptionReceiver.stateToWrite(COMPONENT_ENABLED_STATE_ENABLED, hasResumptionItem = true))
    }
}
