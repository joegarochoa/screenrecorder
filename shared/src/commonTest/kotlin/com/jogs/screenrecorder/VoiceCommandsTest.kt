package com.jogs.screenrecorder

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class VoiceCommandsTest {

    @Test
    fun matcherIsCaseAndPunctuationInsensitive() {
        val s = VoiceCommandSettings(enabled = true)
        assertEquals(VoiceCommand.START, VoiceCommandMatcher.match("Please START RECORDING!", s))
        assertEquals(VoiceCommand.PAUSE, VoiceCommandMatcher.match("pause recording.", s))
    }

    @Test
    fun matcherDisabledOrBlankReturnsNull() {
        assertNull(VoiceCommandMatcher.match("start recording", VoiceCommandSettings(enabled = false)))
        val blanks = VoiceCommandSettings(startPhrase = " ", enabled = true)
        assertNull(VoiceCommandMatcher.match("start recording", blanks))
    }

    @Test
    fun matcherPrefersLongestCustomPhrase() {
        val s = VoiceCommandSettings(
            startPhrase = "record",
            stopPhrase = "stop the recording now",
            enabled = true,
        )
        assertEquals(VoiceCommand.STOP, VoiceCommandMatcher.match("stop the recording now", s))
        assertEquals(VoiceCommand.START, VoiceCommandMatcher.match("record", s))
    }

    @Test
    fun controllerRoutesVoiceCommandsThroughStateMachine() {
        val c = RecorderController()
        // Disabled by default: nothing happens.
        assertNull(c.onVoiceTranscript("start recording"))
        assertEquals(RecorderPhase.IDLE, c.phase)

        c.setVoiceListening(true)
        assertEquals(VoiceCommand.START, c.onVoiceTranscript("start recording"))
        assertEquals(RecorderPhase.COUNTDOWN, c.phase)
        repeat(3) { c.tickOneSecond() }
        assertEquals(RecorderPhase.RECORDING, c.phase)

        assertEquals(VoiceCommand.PAUSE, c.onVoiceTranscript("pause recording"))
        assertEquals(RecorderPhase.PAUSED, c.phase)

        assertEquals(VoiceCommand.RESUME, c.onVoiceTranscript("resume recording"))
        assertEquals(RecorderPhase.RECORDING, c.phase)

        assertEquals(VoiceCommand.STOP, c.onVoiceTranscript("stop recording"))
        assertEquals(RecorderPhase.IDLE, c.phase)
        assertEquals(1, c.recordings.size)
    }

    @Test
    fun externalStartCommandResumesWhilePaused() {
        val c = RecorderController()
        c.pressStartStop()
        repeat(3) { c.tickOneSecond() }
        c.pressPauseResume()
        assertEquals(RecorderPhase.PAUSED, c.phase)
        c.onVoiceCommand(VoiceCommand.START) // ●Rec / voice "start" while paused
        assertEquals(RecorderPhase.RECORDING, c.phase)
    }

    @Test
    fun customPhrasesReplaceDefaults() {
        val c = RecorderController()
        c.setVoiceListening(true)
        c.setVoicePhrase(VoiceCommand.START, "banana record")
        assertEquals(VoiceCommand.START, c.onVoiceTranscript("banana record please"))
        // Default start phrase no longer matches after customization.
        val c2 = RecorderController()
        c2.setVoiceListening(true)
        c2.setVoicePhrase(VoiceCommand.START, "banana record")
        assertNull(c2.onVoiceTranscript("start recording"))
    }
}
