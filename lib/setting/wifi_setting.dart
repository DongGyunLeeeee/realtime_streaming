import 'dart:io';
import 'package:flutter/material.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/services.dart';

// ★ 방금 만든 설정 파일 임포트
import '../config.dart';

class WifiSettingTile extends StatefulWidget {
  const WifiSettingTile({super.key});

  @override
  State<WifiSettingTile> createState() => _WifiSettingTileState();
}

class _WifiSettingTileState extends State<WifiSettingTile> {
  // ★ [변경] 하드코딩 제거 -> AppConfig 변수 사용
  final String targetWifiName = AppConfig.wifiSSID;
  final String targetWifiPassword = AppConfig.wifiPassword;

  static const platform = MethodChannel(
    'com.example.realtime_streaming/network',
  );

  bool _isConnecting = false;

  Future<void> _connectToTargetWifi() async {
    if (_isConnecting) return;

    setState(() {
      _isConnecting = true;
    });

    // ─────────────────────────────────────────────────────────────
    // [1단계] 권한부터 확인 (순서 변경됨: 권한 -> 와이파이 상태)
    // ─────────────────────────────────────────────────────────────
    var locationStatus = await Permission.location.status;
    if (!locationStatus.isGranted) {
      locationStatus = await Permission.location.request();
      if (!locationStatus.isGranted) {
        if (!mounted) return;
        _showResultDialog(
          "권한 필요",
          "Wi-Fi 연결 및 확인을 위해 위치 권한이 필요합니다.",
          isError: true,
        );
        setState(() => _isConnecting = false);
        return;
      }
    }

    // ─────────────────────────────────────────────────────────────
    // [2단계] 와이파이 켜짐 확인 (안드로이드만 체크)
    // iOS는 이 체크가 부정확하므로 건너뛰고 바로 연결 시도로 넘어감
    // ─────────────────────────────────────────────────────────────
    if (Platform.isAndroid) {
      bool isWifiEnabled = await WiFiForIoTPlugin.isEnabled();
      if (!isWifiEnabled) {
        if (!mounted) return;

        // 혹시 모르니 한 번 더 켜달라고 요청 (Android API 29 미만 호환용)
        // API 29+에서는 설정창으로 보내야 함 (이미 다이얼로그 로직에 구현하셨음)
        await WiFiForIoTPlugin.setEnabled(true);

        // 다시 체크
        bool checkAgain = await WiFiForIoTPlugin.isEnabled();
        if (!checkAgain) {
          _showWifiOffDialog();
          setState(() => _isConnecting = false);
          return;
        }
      }
    }

    if (!mounted) return;
    _showLoadingDialog("Wi-Fi 연결 중...\n($targetWifiName)");

    try {
      if (Platform.isAndroid) {
        await WiFiForIoTPlugin.disconnect();
      }

      // 2. 연결 시도
      // iOS는 여기서 결과가 false가 나와도 실제로는 붙는 경우가 많음
      await WiFiForIoTPlugin.connect(
        targetWifiName,
        password: targetWifiPassword,
        security: NetworkSecurity.WPA,
        joinOnce: true,
        withInternet: false,
      ).timeout(const Duration(seconds: 15), onTimeout: () => false); // 타임아웃 추가

      // 3. [핵심 수정] 연결 결과 확인 (Double Check)
      // connect 함수의 리턴값만 믿지 말고, 실제 SSID를 확인합니다.
      // 연결 직후 바로 반영 안 될 수 있으니 잠시 대기 후 확인
      await Future.delayed(const Duration(seconds: 2));

      String? currentSSID = await WiFiForIoTPlugin.getSSID();
      String cleanSSID = (currentSSID ?? "").replaceAll('"', ''); // 따옴표 제거

      bool isReallyConnected = (cleanSSID == targetWifiName);

      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context); // 로딩 창 닫기
      }

      if (isReallyConnected) {
        // --- 성공 로직 ---
        if (Platform.isAndroid) {
          try {
            await platform.invokeMethod('bindProcessToNetwork');
          } catch (_) {}
        }

        if (!mounted) return;
        _showResultDialog(
          "연결 성공",
          "✅ $targetWifiName 에 연결되었습니다.",
          isError: false,
        );
      } else {
        // --- 실패 로직 ---
        if (!mounted) return;
        _showResultDialog(
          "연결 실패",
          "❌ 연결 확인 실패.\n시스템 설정에서 와이파이가 연결되었는지 확인해주세요.\n(현재: $cleanSSID)",
          isError: true,
        );
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      _showResultDialog("오류", "Error: $e", isError: true);
    } finally {
      if (mounted) setState(() => _isConnecting = false);
    }
  }

  void _showWifiOffDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Wi-Fi 꺼짐"),
        content: const Text("휴대폰의 Wi-Fi 기능이 꺼져 있습니다.\nWi-Fi 기능을 켜주세요."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("확인"),
          ),
        ],
      ),
    );
  }

  void _showLoadingDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 20),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }

  void _showResultDialog(
    String title,
    String content, {
    required bool isError,
  }) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          title,
          style: TextStyle(color: isError ? Colors.red : Colors.green),
        ),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("확인"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        Icons.wifi,
        color: _isConnecting ? Colors.grey : Colors.orange,
      ),
      title: Text("Wi-Fi 연결 ($targetWifiName)"),
      subtitle: const Text("영상 수신을 위해 카메라 와이파이에 연결합니다."),
      trailing: _isConnecting
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: _isConnecting ? null : _connectToTargetWifi,
    );
  }
}
