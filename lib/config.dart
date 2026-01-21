import 'package:vector_math/vector_math_64.dart' as v;

class AppConfig {
  // [Wi-Fi 설정]
  static const String wifiSSID = "RPi_Radar";
  static const String wifiPassword = "12345678";

  // [네트워크 설정]
  static const String rtspUrl = "rtsp://192.168.50.1:8554/test";
  static const int radarPort = 8888;

  // [블루투스 설정]
  static const String bluetoothDeviceName = "SEERU";
  static const String bluetoothDeviceUuid =
      "00001111-0000-1000-8000-00805F9B34FB";

  // 기존 스트리밍 커맨드
  static const String bluetoothCommandStreamOn = "STREAM_ON";
  static const String bluetoothCommandStreamOff = "STREAM_OFF";

  static const String bluetoothNotifyStartStream = "START_STREAM";
  static const String bluetoothNotifyStopStream = "STOP_STREAM";

  // 레이다 제어 커맨드
  static const String bluetoothCommandRadarOn = "RADAR_ON";
  static const String bluetoothCommandRadarOff = "RADAR_OFF";

  // 레이더 센서 설치 위치 (x, y, z)
  static final v.Vector3 radarSensorPosition = v.Vector3(0, 0, 0.3);
}
