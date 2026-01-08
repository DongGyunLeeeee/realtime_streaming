package com.example.realtime_streaming // ★ 본인의 패키지명으로 꼭 확인!

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.example.realtime_streaming/network" // 채널 이름

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "bindProcessToNetwork") {
                bindProcessToNetwork()
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun bindProcessToNetwork() {
        val connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        
        // 와이파이 네트워크를 찾겠다는 요청서 작성
        val builder = NetworkRequest.Builder()
        builder.addTransportType(NetworkCapabilities.TRANSPORT_WIFI)

        val networkCallback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                super.onAvailable(network)
                try {
                    // ★ 핵심: 이 앱(Process)의 모든 통신을 찾은 와이파이 네트워크에 강제로 묶어버림
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        connectivityManager.bindProcessToNetwork(network)
                    } else {
                        // 구형 안드로이드 호환용
                        ConnectivityManager.setProcessDefaultNetwork(network)
                    }
                    println("✅ Android Native: App bound to Wi-Fi Network successfully!")
                } catch (e: Exception) {
                    println("❌ Android Native: Failed to bind to network: $e")
                }
            }
        }

        // 네트워크 요청 시작 (타임아웃 없이 와이파이 찾으면 바로 바인딩)
        connectivityManager.requestNetwork(builder.build(), networkCallback)
    }
}