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

  final String cmdRadarOn = AppConfig.bluetoothCommandRadarOn;
  final String cmdRadarOff = AppConfig.bluetoothCommandRadarOff;

  final String notifyStartStream = AppConfig.bluetoothNotifyStartStream;
  final String notifyStopStream = AppConfig.bluetoothNotifyStopStream;

  // 플레이어 매니저
  late final RtspPlayerManager _playerManager;
  bool _isPlaying = false; // 영상 스트리밍 상태
  bool _isRadarScanning = false; // 레이다 수신 상태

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
    // 1. 플레이어 초기화 (재생은 아직 안 함)
    _playerManager = RtspPlayerManager(onLog: _addLog);
    _playerManager.init();

    _initBlePermissions();
    _checkWifiStatus();

    // 2. 레이다 리시버 초기화 (포트는 아직 안 뗍니다 -> 리소스 절약)
    _radarReceiver = RadarReceiver();

    // 데이터 리스너는 미리 등록 (데이터가 안 들어오면 동작 안 함)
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
    _radarReceiver.stop(); // 앱 꺼질 때 소켓 닫기
    _playerManager.dispose();
    _connectionSubscription?.cancel();
    _connectedDevice?.disconnect();
    super.dispose();
  }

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
              // 연결 끊기면 수신도 중지하는 것이 안전함
              _stopStreamAction();
              _stopRadarAction();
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
        // _addLog(service.uuid.toString().toUpperCase()); // 로그 너무 많으면 주석 처리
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
              _addLog("[수신 Notify]: $msg");

              // ★ [하드웨어 알림 수신 시] 영상/레이다 모두 제어
              if (msg == notifyStartStream) {
                _addLog("📡 모듈 요청 -> 전체 시스템 시작");
                _startStreamAction(); // 영상 켜기
                _startRadarAction(); // 레이다 켜기
              } else if (msg == notifyStopStream) {
                _addLog("📡 모듈 요청 -> 전체 시스템 중지");
                _stopStreamAction(); // 영상 끄기
                _stopRadarAction(); // 레이다 끄기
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

  // ─────────────────────────────────────────────────────────────
  // ★ [핵심] 실제 리소스를 켜고 끄는 로직 (와이파이 데이터 수신부)
  // ─────────────────────────────────────────────────────────────

  // [영상] 시작 (RTSP Play)
  Future<void> _startStreamAction() async {
    if (_isPlaying) return; // 이미 켜져있으면 패스

    await _playerManager.play(AppConfig.rtspUrl);

    setState(() => _isPlaying = true);
    _addLog("▶️ 영상 스트리밍 수신 시작");
  }

  // [영상] 중지 (RTSP Stop)
  Future<void> _stopStreamAction() async {
    if (!_isPlaying) return;

    await _playerManager.stop();

    setState(() => _isPlaying = false);
    _addLog("⏹️ 영상 스트리밍 수신 중지");
  }

  // [레이다] 시작 (UDP Socket Open)
  Future<void> _startRadarAction() async {
    if (_isRadarScanning) return; // 이미 켜져있으면 패스

    // Config에 있는 포트 번호로 소켓 열기
    await _radarReceiver.start(AppConfig.radarPort);

    setState(() => _isRadarScanning = true);
    _addLog("📡 레이다 UDP 수신 시작 (Port: ${AppConfig.radarPort})");
  }

  // [레이다] 중지 (UDP Socket Close)
  Future<void> _stopRadarAction() async {
    if (!_isRadarScanning) return;

    _radarReceiver.stop(); // 소켓 닫아서 리소스 반환

    setState(() => _isRadarScanning = false);
    _addLog("🛑 레이다 UDP 수신 중지");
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
        leadingWidth: 150,
        leading: Padding(
          padding: const EdgeInsets.only(left: 8.0),
          child: Image.asset(
            'assets/logo_wo_background.png',
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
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
            // [레이다 영역]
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

            // [레이다 제어 버튼]
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_connectedDevice != null && !_isRadarScanning)
                          ? () {
                              _sendCommand(cmdRadarOn); // 1. 명령 전송
                              _startRadarAction(); // 2. 내 앱 수신 시작
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.radar),
                      label: const Text("Radar 시작"),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_connectedDevice != null && _isRadarScanning)
                          ? () {
                              _sendCommand(cmdRadarOff); // 1. 명령 전송
                              _stopRadarAction(); // 2. 내 앱 수신 중지
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.stop_circle),
                      label: const Text("Radar 중지"),
                    ),
                  ),
                ],
              ),
            ),

            // [비디오 영역]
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

            // [스트리밍 제어 버튼]
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_connectedDevice != null && !_isPlaying)
                          ? () {
                              _sendCommand(cmdStreamOn); // 1. 명령 전송
                              _startStreamAction(); // 2. 내 앱 수신 시작
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                      ),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text("Streaming 시작"),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isPlaying
                          ? () {
                              if (_connectedDevice != null) {
                                _sendCommand(cmdStreamOff); // 1. 명령 전송
                              }
                              _stopStreamAction(); // 2. 내 앱 수신 중지
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                      ),
                      icon: const Icon(Icons.stop),
                      label: const Text("Streaming 중지"),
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
