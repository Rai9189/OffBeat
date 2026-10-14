package com.rai9189.offbeat

import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity shares the Flutter engine with the background audio
// service, so the app and the notification control the same player.
class MainActivity : AudioServiceActivity()
