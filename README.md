# realtime_streaming

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

##MediaMTX 실행

cat >/tmp/mediamtx.yml <<'YML'
logLevel: debug
rtspAddress: 0.0.0.0:8554
rtspTransports: [udp, tcp]
paths:
  all:
    source: publisher
YML

mediamtx /tmp/mediamtx.yml

##FFMPEG 송신

ffmpeg -re -f lavfi -i testsrc=size=1280x720:rate=30 \
-c:v libx264 -pix_fmt yuv420p \
-preset ultrafast -tune zerolatency \
-g 30 \
-f rtsp rtsp://localhost:8554/test

##RTSP URL 송신(파이썬)
###Target_IP와 msg 속 url을 각각 받는 ip(앱)와 보내는 ip(서버)에 맞게 수정해야 함.
python3 - <<'PY'
import socket, json
TARGET_IP = "10.225.79.176"
PORT = 5555
msg = json.dumps({"type":"start","url":"rtsp://10.225.79.176:8554/test"}).encode()
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.sendto(msg, (TARGET_IP, PORT))
PY


##BLE 관련
### 하단의 BLE 관련 변수들은 기기에 맞게 설정해줘야 함.
  // --- BLE 관련 변수 ---
  // 임베디드 기기의 이름 (이 이름으로 검색해서 자동 연결 시도)
  final String targetDeviceName = "MY_ESP32_DEVICE";

  // 임베디드 기기에서 설정한 UUID (실제 기기 값으로 변경 필요)
  final String serviceUuid = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E";
  final String writeCharUuid =
      "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"; // Rx (기기 입장에서)
  final String readCharUuid =
      "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"; // Tx (기기 입장에서)

