import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// RTSP 영상 재생을 전담하는 매니저 클래스
class RtspPlayerManager {
  // UI에 로그를 띄우기 위한 콜백 함수 (선택사항)
  final Function(String)? onLog;

  late final Player _player;
  late final VideoController _controller;

  // 외부에서 컨트롤러가 필요할 때(Video 위젯 등) 가져다 쓰도록 getter 제공
  VideoController get controller => _controller;

  RtspPlayerManager({this.onLog});

  /// [초기화] 플레이어 설정 및 옵션 적용
  void init() {
    _player = Player(
      configuration: const PlayerConfiguration(
        vo: 'gpu', // GPU 가속
        bufferSize: 1024 * 32,
      ),
    );

    _controller = VideoController(_player);

    // libmpv 저지연 옵션 설정
    final mpv = _player.platform as dynamic;
    mpv.setProperty('rtsp-transport', 'tcp'); // TCP 사용 (안정성)
    mpv.setProperty('profile', 'low-latency'); // 저지연 프로필
    mpv.setProperty('cache', 'no'); // 캐시 끔

    _log("🎥 플레이어 초기화 완료");
  }

  /// [재생] RTSP 주소를 받아 재생 시작
  Future<void> play(String url) async {
    _log("▶️ Player: 재생 요청 ($url)");
    await _player.open(Media(url), play: true);
  }

  /// [중지] 재생 멈춤
  Future<void> stop() async {
    _log("⏹️ Player: 재생 중지");
    await _player.stop();
  }

  /// [해제] 메모리 누수 방지
  void dispose() {
    _player.dispose();
  }

  // 내부 로그 함수
  void _log(String msg) {
    if (onLog != null) {
      onLog!(msg);
    } else {
      debugPrint(msg);
    }
  }
}
