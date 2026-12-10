package com.praha.stream.media3

/** Dialogue boost strength. Ported from NuvioMobile's night-mode presets. */
enum class NightMode(val settingValue: String) {
    OFF("off"),
    LIGHT("light"),
    MEDIUM("medium"),
    STRONG("strong");

    companion object {
        fun fromSettingValue(value: String?): NightMode =
            entries.firstOrNull { it.settingValue == value } ?: OFF
    }
}
