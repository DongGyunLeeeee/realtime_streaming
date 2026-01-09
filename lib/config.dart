import 'package:vector_math/vector_math_64.dart' as v;

class AppConfig {
  // [Wi-Fi 설정]
  static const String wifiSSID = "MacBook Air"; // AP 모듈의 와이파이 이름
  static const String wifiPassword = "password1234"; // 와이파이 비밀번호

  // [네트워크 설정]
  // RTSP 전체 주소 (영상 재생용)
  static const String rtspUrl = "rtsp://192.168.3.1:8554/test";

  // [블루투스 설정]
  static const String bluetoothDeviceName = "MacBook Air"; // 연결할 BLE 기기 이름
  static const String bluetoothDeviceUuid = "1111";
  static const String bluetoothCommandStreamOn = "STREAM_ON"; // 앱 -> 기기
  static const String bluetoothCommandStreamOff = "STREAM_OFF"; // 앱 -> 기기
  static const String bluetoothNotifyStartStream = "START_STREAM"; // 기기 -> 앱
  static const String bluetoothNotifyStopStream = "STOP_STREAM"; // 기기 -> 앱

  // 레이더 센서 설치 위치 (x, y, z)
  static final v.Vector3 radarSensorPosition = v.Vector3(0, 0, 0.3);
}
