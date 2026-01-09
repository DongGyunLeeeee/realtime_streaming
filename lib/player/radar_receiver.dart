import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

class RadarReceiver {
  RawDatagramSocket? _socket;

  final StreamController<Map<String, dynamic>> _frameStreamCtrl =
      StreamController.broadcast();
  Stream<Map<String, dynamic>> get frameStream => _frameStreamCtrl.stream;

  final Map<int, Map<int, Uint8List>> _buffer = {};
  final Map<int, int> _totalPacketsInfo = {};

  // ★ [핵심] 가장 최근에 받은 프레임 번호를 기록
  int _latestFrameId = -1;

  Future<void> start(int port) async {
    _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    debugPrint("📡 Radar UDP Listening on port $port (Latest-First Mode)");

    _socket!.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? dg = _socket!.receive();
        if (dg != null) {
          _processPacket(dg.data);
        }
      }
    });

    // ★ [삭제] 이제 타이머는 필요 없습니다!
    // 들어오는 패킷이 스스로 청소부 역할을 하니까요.
  }

  void stop() {
    _socket?.close();
  }

  void _processPacket(Uint8List packet) {
    if (packet.length < 8) return;

    final byteData = ByteData.sublistView(packet);
    final frameId = byteData.getUint32(0, Endian.big);
    final totalPackets = byteData.getUint16(4, Endian.big);
    final packetIndex = byteData.getUint16(6, Endian.big);
    final chunkData = packet.sublist(8);

    // ─────────────────────────────────────────────────────────────
    // ★ [핵심 로직] 최신 프레임 우선 정책
    // ─────────────────────────────────────────────────────────────

    // 1. 더 최신 프레임이 들어왔다면?
    if (frameId > _latestFrameId) {
      // "새 프레임이 시작됐다! 지난 프레임(미완성)들은 이제 필요 없다."
      // 과감하게 이전 버퍼를 다 비웁니다.
      _buffer.clear();
      _totalPacketsInfo.clear();

      // 최신 번호 갱신
      _latestFrameId = frameId;
    }
    // 2. 이미 지나간(오래된) 프레임 패킷이 지각해서 도착했다면?
    else if (frameId < _latestFrameId) {
      // "이미 53번 프레임 처리 중인데 52번 패킷이 이제 왔니? 넌 아웃이야."
      return; // 가차 없이 무시 (Drop)
    }

    // ─────────────────────────────────────────────────────────────
    // 이 아래는 기존과 동일 (현재 최신 프레임 조립)
    // ─────────────────────────────────────────────────────────────

    if (!_buffer.containsKey(frameId)) {
      _buffer[frameId] = {};
      _totalPacketsInfo[frameId] = totalPackets;
    }
    _buffer[frameId]![packetIndex] = chunkData;

    // 다 모였으면 조립
    if (_buffer[frameId]!.length == totalPackets) {
      _reassembleFrame(frameId, totalPackets);
    }
  }

  void _reassembleFrame(int frameId, int totalCount) {
    final builder = BytesBuilder();
    for (int i = 0; i < totalCount; i++) {
      if (_buffer[frameId]!.containsKey(i)) {
        builder.add(_buffer[frameId]![i]!);
      } else {
        return; // 여기 올 일은 거의 없겠지만 방어 코드
      }
    }

    try {
      String jsonString = utf8.decode(builder.toBytes());
      Map<String, dynamic> jsonData = json.decode(jsonString);
      _frameStreamCtrl.add(jsonData);

      // 조립 완료 후에도 메모리 정리는 필요합니다.
      // (다음 프레임 오기 전까지 잠깐 유지되는 걸 방지)
      _buffer.remove(frameId);
      _totalPacketsInfo.remove(frameId);
    } catch (e) {
      debugPrint("❌ Frame $frameId Decode Error: $e");
    }
  }
}
