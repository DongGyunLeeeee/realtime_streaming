import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart'; // Video 위젯은 여기서 씀
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_iot/wifi_iot.dart';

import 'setting/setting_page.dart';
import 'config.dart';
import 'player/rtsp_player_manager.dart'; // ★ [추가] 분리한 매니저 import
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
  final String notifyStartStream = AppConfig.bluetoothNotifyStartStream;
  final String notifyStopStream = AppConfig.bluetoothNotifyStopStream;

  // --- ★ [변경] 플레이어 매니저 ---
  late final RtspPlayerManager _playerManager;
  bool _isPlaying = false; // UI 상태용 변수는 유지

  // radar
  late final RadarReceiver _radarReceiver;
  List<dynamic> _currentPointCloud = []; // 현재 화면에 그릴 점들

  // --- 블루투스 & 와이파이 ---
  BluetoothDevice? _connectedDevice;
  bool _isWifiConnected = false;

  BluetoothCharacteristic? _writeCharacteristic;
  BluetoothCharacteristic? _readCharacteristic;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  final List<String> _logs = [];

  @override
  void initState() {
    super.initState();

    // ★ [변경] 플레이어 매니저 생성 및 초기화
    // onLog에 _addLog를 연결해주면 매니저 내부 로그도 화면에 뜹니다.
    _playerManager = RtspPlayerManager(onLog: _addLog);
    _playerManager.init();

    _initBlePermissions();
    _checkWifiStatus();
    // 레이다 리시버 시작
    _radarReceiver = RadarReceiver();
    _radarReceiver.start(8888); // 8888 포트 리스닝

    // 데이터 들어오면 화면 갱신
    _radarReceiver.frameStream.listen((data) {
      if (mounted) {
        setState(() {
          // JSON 구조에 따라 키값 확인 필요 ('pointCloud' 라고 가정)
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
    _playerManager.dispose(); // ★ [변경] 매니저 정리
    _connectionSubscription?.cancel();
    _connectedDevice?.disconnect();
    super.dispose();
  }

  // ... (와이파이, 블루투스 권한/연결 로직은 기존과 동일하므로 생략하지 않고 그대로 유지) ...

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

              // ★ [변경] 매니저 함수 호출로 변경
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

  // --- ★ [변경] 플레이어 제어 액션 (Wrapper Functions) ---
  Future<void> _startStreamAction() async {
    if (_connectedDevice == null) {
      _addLog("⚠️ 블루투스 연결 필요");
      return;
    }
    if (_isPlaying) return;

    // 매니저에게 위임
    await _playerManager.play(AppConfig.rtspUrl);
    setState(() => _isPlaying = true);
  }

  Future<void> _stopStreamAction() async {
    // 매니저에게 위임
    await _playerManager.stop();
    setState(() => _isPlaying = false);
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
                  color: Colors.black, // 배경 완전 검정
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.greenAccent),
                ),
                // ★ [변경] Stack 구조 단순화
                child: ClipRRect(
                  // 둥근 테두리 안으로 3D 화면이 잘리도록
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    children: [
                      // 1. 3D 뷰어 (이제 이걸 손가락으로 돌릴 수 있음!)
                      RadarVisualizer(
                        pointCloud: _currentPointCloud,
                        // ★ config.dart에 박아둔 센서 위치 전달
                        sensorLocation: AppConfig.radarSensorPosition,
                      ),

                      // 2. 텍스트 정보 (좌측 하단)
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
                            // 범례 설명 업데이트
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

            // ★ [변경] Video 위젯 사용 부분
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Container(
                  color: Colors.black,
                  // 매니저가 가지고 있는 컨트롤러를 연결
                  child: Video(controller: _playerManager.controller),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // 버튼 영역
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
                      label: const Text("시작"),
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
                      label: const Text("중지"),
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
