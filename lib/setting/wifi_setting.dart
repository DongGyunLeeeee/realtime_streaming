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

    bool isWifiEnabled = await WiFiForIoTPlugin.isEnabled();
    if (!isWifiEnabled) {
      if (!mounted) return;
      _showWifiOffDialog();
      setState(() => _isConnecting = false);
      return;
    }

    var locationStatus = await Permission.location.status;
    if (!locationStatus.isGranted) {
      locationStatus = await Permission.location.request();
      if (!locationStatus.isGranted) {
        if (!mounted) return;
        _showResultDialog("권한 필요", "Wi-Fi 연결을 위해 위치 권한이 필요합니다.", isError: true);
        setState(() => _isConnecting = false);
        return;
      }
    }

    if (!mounted) return;
    _showLoadingDialog("Wi-Fi 연결 중...\n($targetWifiName)");

    try {
      await WiFiForIoTPlugin.disconnect();

      bool isConnected = await WiFiForIoTPlugin.connect(
        targetWifiName,
        password: targetWifiPassword,
        security: NetworkSecurity.WPA,
        joinOnce: true,
        withInternet: false,
      );

      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      if (isConnected) {
        if (Platform.isAndroid) {
          try {
            await platform.invokeMethod('bindProcessToNetwork');
            debugPrint("✅ 안드로이드 네트워크 바인딩 성공 (LTE 차단됨)");
          } catch (e) {
            debugPrint("❌ 안드로이드 네트워크 바인딩 실패: $e");
          }
        }

        if (!mounted) return;
        _showResultDialog(
          "연결 성공",
          "✅ $targetWifiName 에 연결되었습니다.\n(네트워크 고정 완료)",
          isError: false,
        );
      } else {
        String? currentSSID = await WiFiForIoTPlugin.getSSID();
        String cleanSSID = (currentSSID ?? "").replaceAll('"', '');

        if (!mounted) return;

        if (cleanSSID == targetWifiName) {
          if (Platform.isAndroid) {
            try {
              await platform.invokeMethod('bindProcessToNetwork');
            } catch (_) {}
          }

          _showResultDialog(
            "연결됨",
            "이미 $targetWifiName 에 연결되어 있습니다.",
            isError: false,
          );
        } else {
          _showResultDialog(
            "연결 실패",
            "❌ 연결하지 못했습니다.\n기기 전원과 거리를 확인해주세요.",
            isError: true,
          );
        }
      }
    } catch (e) {
      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      if (!mounted) return;
      _showResultDialog("오류 발생", "시스템 오류: $e", isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isConnecting = false;
        });
      }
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
