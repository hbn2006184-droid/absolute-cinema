package com.hbn.cinema_phone

import io.flutter.embedding.engine.plugins.FlutterPlugin

/** CinemaPhonePlugin */
class CinemaPhonePlugin :
    FlutterPlugin,
    CinemaPhonePluginApi {
    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        CinemaPhonePluginApi.setUp(flutterPluginBinding.binaryMessenger, this)
    }

    override fun getPlatformVersion(): String = "Android ${android.os.Build.VERSION.RELEASE}"

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        CinemaPhonePluginApi.setUp(binding.binaryMessenger, null)
    }
}
