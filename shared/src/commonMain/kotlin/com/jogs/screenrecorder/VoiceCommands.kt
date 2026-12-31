package com.jogs.screenrecorder

enum class VoiceCommand {
    START, STOP, PAUSE, RESUME,
}

/**
 * User-defined voice command phrases (owner spec 2026-12-31).
 * The Swift listener reads the same phrases from UserDefaults on device;
 * these defaults mirror each other — keep them in sync when edited.
 * True speaker-*identity* verification (only owner's voice timbre) is
 * not provided by the Speech framework and is deferred; protection
 * against game/video audio is mic-only input + custom exact phrases.
 */
data class VoiceCommandSettings(
    val startPhrase: String = "start recording",
    val stopPhrase: String = "stop recording",
    val pausePhrase: String = "pause recording",
    val resumePhrase: String = "resume recording",
    val enabled: Boolean = false,
) {
    fun phrases(): Map<VoiceCommand, String> = mapOf(
        VoiceCommand.START to startPhrase,
        VoiceCommand.STOP to stopPhrase,
        VoiceCommand.PAUSE to pausePhrase,
        VoiceCommand.RESUME to resumePhrase,
    )
}

object VoiceCommandMatcher {
    fun normalize(text: String): String =
        text.lowercase().trim()
            .trim('.', '!', '?', ',', '"', '\'')
            .replace(Regex("\\s+"), " ")

    /**
     * Longest-phrase-first contains-match on the normalized transcript.
     * Returns null for empty/custom-blank phrases or no match.
     */
    fun match(transcript: String, settings: VoiceCommandSettings): VoiceCommand? {
        if (!settings.enabled) return null
        val normalized = normalize(transcript)
        if (normalized.isEmpty()) return null
        return settings.phrases().entries
            .map { (command, phrase) -> command to normalize(phrase) }
            .filter { (_, phrase) -> phrase.isNotEmpty() && normalized.contains(phrase) }
            .maxByOrNull { (_, phrase) -> phrase.length }
            ?.first
    }
}
