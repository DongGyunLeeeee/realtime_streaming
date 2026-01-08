import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

// 분리한 파일 import
import 'wifi_setting.dart';
import 'bluetooth_setting.dart';

class SettingsPage extends StatelessWidget {
  final List<String> logs;
  // [삭제됨] final String targetDeviceName; <-- 이제 필요 없음 (Config 사용)

  // 연결 로직은 부모(StreamPage)가 알고 있으므로 함수만 전달받음
  final Future<bool> Function(BluetoothDevice) onDeviceSelected;

  const SettingsPage({
    super.key,
    required this.logs,
    // [삭제됨] required this.targetDeviceName,
    required this.onDeviceSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("설정 및 로그")),
      body: Column(
        children: [
          // 1. 와이파이 설정 (wifi_setting.dart)
          // 내부에서 AppConfig.wifiSSID를 직접 참조함
          const WifiSettingTile(),

          const Divider(height: 1),

          // 2. 블루투스 설정 (bluetooth_setting.dart)
          // [변경] targetDeviceName 파라미터 전달 제거
          BluetoothSettingTile(onDeviceSelected: onDeviceSelected),

          const Divider(thickness: 5, color: Colors.grey),

          // 3. 로그 섹션 (데이터 표시용)
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                "통신 로그",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ),

          Expanded(
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(
                horizontal: 8.0,
                vertical: 4.0,
              ),
              padding: const EdgeInsets.all(8.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.black),
              ),
              child: logs.isEmpty
                  ? const Center(
                      child: Text(
                        "로그가 없습니다.",
                        style: TextStyle(color: Colors.black),
                      ),
                    )
                  : ListView.separated(
                      itemCount: logs.length,
                      separatorBuilder: (context, index) =>
                          const Divider(height: 1, color: Colors.white),
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            logs[index],
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black,
                              fontFamily: 'Courier',
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
