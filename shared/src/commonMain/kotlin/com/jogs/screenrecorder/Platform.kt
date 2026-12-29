package com.jogs.screenrecorder

interface Platform {
    val name: String
}

expect fun getPlatform(): Platform
