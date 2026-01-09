import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_iot/wifi_iot.dart';

import 'setting/setting_page.dart';
import 'config.dart';
import 'player/rtsp_player_manager.dart';
import 'player/radar_receiver.dart';
import 'player/radar_visualizer.dart';

class StreamPage extends StatefulWidget {
  const StreamPage({super.key});

  @override
  State<StreamPage> createState() => _StreamPageState();
}

class _StreamPageState extends State<StreamPage> {
  // --- 설정 (AppConfig) ---
  final String targetDeviceName = AppConfig.bluetoothDeviceName;
  final String targetServiceUuid = AppConfig.bluetoothDeviceUuid;

  // --- 프로토콜 ---
  final String cmdStreamOn = AppConfig.bluetoothCommandStreamOn;
  final String cmdStreamOff = AppConfig.bluetoothCommandStreamOff;

  // ★ [추가] 레이다 커맨드 가져오기
  final String cmdRadarOn = AppConfig.bluetoothCommandRadarOn;
  final String cmdRadarOff = AppConfig.bluetoothCommandRadarOff;

  final String notifyStartStream = AppConfig.bluetoothNotifyStartStream;
  final String notifyStopStream = AppConfig.bluetoothNotifyStopStream;

  // 플레이어 매니저
  late final RtspPlayerManager _playerManager;
  bool _isPlaying = false; // 스트리밍 상태
  bool _isRadarScanning = false; // ★ [추가] 레이다 작동 상태

  // radar
  late final RadarReceiver _radarReceiver;
  List<dynamic> _currentPointCloud = [];

  // 블루투스 & 와이파이
  BluetoothDevice? _connectedDevice;
  bool _isWifiConnected = false;

  BluetoothCharacteristic? _writeCharacteristic;
  BluetoothCharacteristic? _readCharacteristic;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  final List<String> _logs = [];

  @override
  void initState() {
    super.initState();
    _playerManager = RtspPlayerManager(onLog: _addLog);
    _playerManager.init();

    _initBlePermissions();
    _checkWifiStatus();

    _radarReceiver = RadarReceiver();
    _radarReceiver.start(8888);

    _radarReceiver.frameStream.listen((data) {
      if (mounted) {
        setState(() {
          if (data.containsKey('pointCloud') && data['pointCloud'] != null) {
            _currentPointCloud = data['pointCloud'];
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _radarReceiver.stop();
    _playerManager.dispose();
    _connectionSubscription?.cancel();
    _connectedDevice?.disconnect();
    super.dispose();
  }

  // ... (와이파이, 블루투스 연결/탐색 로직은 기존과 동일하므로 생략) ...
  // _checkWifiStatus, _initBlePermissions, _connectToDevice, _discoverServices, _sendCommand 등 기존 유지

  // --- [와이파이 체크] ---
  Future<void> _checkWifiStatus() async {
    bool isConnected = await WiFiForIoTPlugin.isConnected();
    if (mounted) setState(() => _isWifiConnected = isConnected);
  }

  // --- [블루투스 권한] ---
  Future<void> _initBlePermissions() async {
    if (Platform.isAndroid) {
      await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();
    }
  }

  // --- [블루투스 연결] ---
  Future<bool> _connectToDevice(BluetoothDevice device) async {
    _addLog("🔗 '${device.platformName}' 연결 시도...");
    try {
      await device.connect(autoConnect: false);
      _addLog("✅ 연결 성공!");
      setState(() => _connectedDevice = device);

      _connectionSubscription?.cancel();
      _connectionSubscription = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _addLog("❌ 연결 끊김");
          if (mounted) {
            setState(() {
              _connectedDevice = null;
              _writeCharacteristic = null;
              _readCharacteristic = null;
            });
          }
        }
      });

      await _discoverServices(device);
      return true;
    } catch (e) {
      _addLog("❌ 연결 실패: $e");
      return false;
    }
  }

  // --- [서비스 탐색] ---
  Future<void> _discoverServices(BluetoothDevice device) async {
    try {
      _addLog("🔍 서비스 탐색...");
      List<BluetoothService> services = await device.discoverServices();
      for (var service in services) {
        _addLog(service.uuid.toString().toUpperCase());
        if (service.uuid.toString().toUpperCase().contains(
          targetServiceUuid.toUpperCase(),
        )) {
          for (var c in service.characteristics) {
            if (c.properties.write || c.properties.writeWithoutResponse) {
              _writeCharacteristic = c;
            }
            if (c.properties.read ||
                c.properties.notify ||
                c.properties.indicate) {
              _readCharacteristic = c;
            }
          }
        }
      }

      if (_writeCharacteristic != null || _readCharacteristic != null) {
        _addLog("✅ 제어 준비 완료");
        if (_readCharacteristic != null &&
            (_readCharacteristic!.properties.notify ||
                _readCharacteristic!.properties.indicate)) {
          final sub = _readCharacteristic!.onValueReceived.listen((value) {
            if (value.isEmpty) return;
            try {
              String msg = utf8.decode(value, allowMalformed: true).trim();
              _addLog("[수신]: $msg");

              if (msg == notifyStartStream) {
                _addLog("📡 모듈 요청 -> 시작");
                _startStreamAction();
              } else if (msg == notifyStopStream) {
                _addLog("📡 모듈 요청 -> 중지");
                _stopStreamAction();
              }
            } catch (_) {}
          });
          device.cancelWhenDisconnected(sub);
          await _readCharacteristic!.setNotifyValue(true);
        }
      } else {
        _addLog("⚠️ 서비스 불일치");
      }
    } catch (e) {
      _addLog("❌ 탐색 에러: $e");
    }
  }

  // --- [명령어 전송] ---
  Future<void> _sendCommand(String command) async {
    if (_connectedDevice != null && _writeCharacteristic != null) {
      try {
        await _writeCharacteristic!.write(
          utf8.encode(command),
          withoutResponse: false,
        );
        _addLog("[전송]: $command");
      } catch (_) {
        _addLog("❌ 전송 실패");
      }
    }
  }

  // --- 플레이어 제어 액션 ---
  Future<void> _startStreamAction() async {
    if (_connectedDevice == null) {
      _addLog("⚠️ 블루투스 연결 필요");
      return;
    }
    if (_isPlaying) return;
    await _playerManager.play(AppConfig.rtspUrl);
    setState(() => _isPlaying = true);
  }

  Future<void> _stopStreamAction() async {
    await _playerManager.stop();
    setState(() => _isPlaying = false);
  }

  // --- ★ [추가] 레이다 제어 액션 ---
  void _startRadarAction() {
    if (_connectedDevice != null) {
      _sendCommand(cmdRadarOn); // 블루투스 전송
      setState(() => _isRadarScanning = true);
    } else {
      _addLog("⚠️ 블루투스 연결 필요");
    }
  }

  void _stopRadarAction() {
    if (_connectedDevice != null) {
      _sendCommand(cmdRadarOff); // 블루투스 전송
      setState(() => _isRadarScanning = false);
    }
  }

  // --- [로그] ---
  void _addLog(String message) {
    if (mounted) setState(() => _logs.insert(0, message));
    debugPrint(message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // ★ [추가] 왼쪽 상단 로고
        leadingWidth: 150, // 로고가 들어갈 공간 너비 (필요시 조절)

        leading: Padding(
          // 왼쪽(벽) 간격 8.0은 유지하고,
          // 위/아래/오른쪽은 여유를 줘서 이미지가 커질 수 있게 함
          padding: const EdgeInsets.only(left: 8.0),
          child: Image.asset(
            'assets/logo_wo_background.png',
            fit: BoxFit.contain, // 비율 유지하면서 공간 꽉 채우기
            alignment: Alignment.centerLeft, // 왼쪽 정렬 (글자가 있다면 왼쪽부터 시작되게)
          ),
        ),

        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi,
              color: _isWifiConnected ? Colors.green : Colors.grey,
              size: 28,
            ),
            const SizedBox(width: 20),
            Icon(
              _connectedDevice != null
                  ? Icons.bluetooth_connected
                  : Icons.bluetooth_disabled,
              color: _connectedDevice != null ? Colors.blueAccent : Colors.grey,
              size: 28,
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => SettingsPage(
                    logs: _logs,
                    onDeviceSelected: _connectToDevice,
                  ),
                ),
              ).then((_) => _checkWifiStatus());
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Radar 영역
            Expanded(
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.greenAccent),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    children: [
                      RadarVisualizer(
                        pointCloud: _currentPointCloud,
                        sensorLocation: AppConfig.radarSensorPosition,
                      ),
                      Positioned(
                        bottom: 10,
                        left: 10,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Points: ${_currentPointCloud.length}",
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              "🟠 Sensor\n🟢 Detected Points\n── Axes (RGB)",
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // ★ [추가] Radar 제어 버튼 (Video 위젯 위쪽)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      // 블루투스 연결되어 있고, 스캔 중이 아닐 때만 활성
                      onPressed: (_connectedDevice != null && !_isRadarScanning)
                          ? _startRadarAction
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.radar), // 아이콘 변경
                      label: const Text("Radar 시작"),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_connectedDevice != null && _isRadarScanning)
                          ? _stopRadarAction
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.stop_circle), // 아이콘 변경
                      label: const Text("Radar 중지"),
                    ),
                  ),
                ],
              ),
            ),

            // Video 영역
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  color: Colors.black,
                  child: Video(
                    controller: _playerManager.controller,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // ★ [변경] Streaming 제어 버튼
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_connectedDevice != null && !_isPlaying)
                          ? () {
                              _sendCommand(cmdStreamOn);
                              _startStreamAction();
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                      ),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text("Streaming 시작"), // 텍스트 변경
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isPlaying
                          ? () {
                              if (_connectedDevice != null) {
                                _sendCommand(cmdStreamOff);
                              }
                              _stopStreamAction();
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                      ),
                      icon: const Icon(Icons.stop),
                      label: const Text("Streaming 중지"), // 텍스트 변경
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
