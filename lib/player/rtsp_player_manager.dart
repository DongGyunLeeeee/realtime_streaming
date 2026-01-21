import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// RTSP 영상 재생을 전담하는 매니저 클래스
class RtspPlayerManager {
  final Function(String)? onLog;

  late final Player _player;
  late final VideoController _controller;

  VideoController get controller => _controller;

  // ★ RTSP 미디어 전송을 UDP로 고정 (RTP over UDP)
  // mpv의 --rtsp-transport=<udp|tcp|...> 옵션에 대응 :contentReference[oaicite:1]{index=1}
  static const String _rtspTransport = 'udp';

  RtspPlayerManager({this.onLog});

  void init() {
    _player = Player(
      configuration: const PlayerConfiguration(
        vo: 'gpu',
        bufferSize: 1024 * 32,
      ),
    );

    _controller = VideoController(_player);

    _applyMpvOptions();

    _log("🎥 플레이어 초기화 완료 (rtsp-transport=$_rtspTransport)");
  }

  void _applyMpvOptions() {
    final mpv = _player.platform as dynamic;

    // mpv 옵션은 보통 "options/<option-name>"로 설정 가능.
    // 환경/버전에 따라 direct property가 먹는 경우도 있어 둘 다 시도.
    void setOpt(String name, dynamic value) {
      try {
        mpv.setProperty('options/$name', value);
      } catch (_) {}
      try {
        mpv.setProperty(name, value);
      } catch (_) {}
    }

    // 저지연 세팅
    setOpt('profile', 'low-latency');
    setOpt('cache', 'no');

    // RTSP transport: UDP 고정
    setOpt('rtsp-transport', _rtspTransport);

    // 필요 시 추가로 더 줄일 수 있는 옵션 (우선은 과하지 않게 유지)
    // setOpt('demuxer-readahead-secs', 0);
    // setOpt('demuxer-max-bytes', 1024 * 256);

    _log(
      "⚙️ mpv options applied: rtsp-transport=$_rtspTransport, profile=low-latency, cache=no",
    );
  }

  Future<void> play(String url) async {
    _log("▶️ Player: 재생 요청 ($url)");
    // 혹시 init 후 다른 코드에서 옵션이 바뀌는 경우를 대비해 재적용
    _applyMpvOptions();
    await _player.open(Media(url), play: true);
  }

  Future<void> stop() async {
    _log("⏹️ Player: 재생 중지");
    await _player.stop();
  }

  void dispose() {
    _player.dispose();
  }

  void _log(String msg) {
    if (onLog != null) {
      onLog!(msg);
    } else {
      debugPrint(msg);
    }
  }
}
