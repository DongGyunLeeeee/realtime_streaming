import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../config.dart'; // ★ [중요] 설정 파일 임포트 경로 확인하세요

class BluetoothSettingTile extends StatelessWidget {
  // [삭제됨] final String targetDeviceName; <-- Config에서 가져오므로 삭제

  // 연결 성공 여부를 반환하는 콜백
  final Future<bool> Function(BluetoothDevice) onDeviceSelected;

  const BluetoothSettingTile({super.key, required this.onDeviceSelected});

  void _showBleScanDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return _BleScanDialog(onDeviceSelected: onDeviceSelected);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.bluetooth_searching, color: Colors.blue),
      // ★ [변경] AppConfig에서 이름 가져와서 표시
      title: Text("내 '${AppConfig.bluetoothDeviceName}' 기기 찾기"),
      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: () => _showBleScanDialog(context),
    );
  }
}

// --- [내부 전용 위젯] 스캔 다이얼로그 ---
class _BleScanDialog extends StatefulWidget {
  final Future<bool> Function(BluetoothDevice) onDeviceSelected;

  const _BleScanDialog({required this.onDeviceSelected});

  @override
  State<_BleScanDialog> createState() => _BleScanDialogState();
}

class _BleScanDialogState extends State<_BleScanDialog> {
  String? _connectingDeviceId;

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  Future<void> _startScan() async {
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
  }

  @override
  void dispose() {
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  Future<void> _handleConnect(BluetoothDevice device) async {
    setState(() => _connectingDeviceId = device.remoteId.toString());

    // 부모(StreamPage)의 연결 로직 실행
    bool success = await widget.onDeviceSelected(device);

    if (!mounted) return;

    if (success) {
      Navigator.of(context).pop(); // 다이얼로그 닫기
      Navigator.of(context).pop(); // 설정 페이지 닫기
    } else {
      setState(() => _connectingDeviceId = null);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("연결 실패. 다시 시도해주세요.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // ★ [변경] AppConfig 사용
          Text("${AppConfig.bluetoothDeviceName} 찾는 중..."),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _startScan),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        height: 300,
        child: StreamBuilder<List<ScanResult>>(
          stream: FlutterBluePlus.scanResults,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            // ★ [필터링] 설정 파일의 이름과 일치하는 기기만 리스트에 표시
            final targetName = AppConfig.bluetoothDeviceName.trim();

            // ★ [필터링] platformName(캐시/디바이스명) 또는 advName(광고명) 중 하나라도 targetName과 같으면 표시
            final results = snapshot.data!.where((r) {
              final platformName = r.device.platformName.trim();
              final advName = r.advertisementData.advName.trim();
              return platformName == targetName || advName == targetName;
            }).toList();

            if (results.isEmpty) {
              return const Center(child: Text("검색된 기기가 없습니다."));
            }

            return ListView.separated(
              itemCount: results.length,
              separatorBuilder: (context, index) => const Divider(),
              itemBuilder: (context, index) {
                final r = results[index];
                final isConnecting =
                    _connectingDeviceId == r.device.remoteId.toString();

                final displayName = r.device.platformName.trim().isNotEmpty
                    ? r.device.platformName.trim()
                    : (r.advertisementData.advName.trim().isNotEmpty
                          ? r.advertisementData.advName.trim()
                          : r.device.remoteId.toString());

                return ListTile(
                  leading: const Icon(Icons.bluetooth, color: Colors.green),
                  title: Text(
                    displayName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(r.device.remoteId.toString()),
                  trailing: ElevatedButton(
                    onPressed: (_connectingDeviceId != null)
                        ? null
                        : () => _handleConnect(r.device),
                    child: isConnecting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text("연결"),
                  ),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text("닫기"),
        ),
      ],
    );
  }
}
