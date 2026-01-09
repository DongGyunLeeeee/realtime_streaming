import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

class RadarReceiver {
  RawDatagramSocket? _socket;

  // 완성된 프레임(JSON)이 들어오면 알려주는 스트림
  final StreamController<Map<String, dynamic>> _frameStreamCtrl =
      StreamController.broadcast();
  Stream<Map<String, dynamic>> get frameStream => _frameStreamCtrl.stream;

  // 조각난 패킷을 모아둘 버퍼: Map<FrameID, Map<PacketIndex, Data>>
  final Map<int, Map<int, Uint8List>> _buffer = {};
  final Map<int, int> _totalPacketsInfo = {}; // 각 프레임의 총 패킷 수 정보

  Future<void> start(int port) async {
    _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    debugPrint("📡 Radar UDP Listening on port $port");

    _socket!.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? dg = _socket!.receive();
        if (dg != null) {
          _processPacket(dg.data);
        }
      }
    });
  }

  void _processPacket(Uint8List packet) {
    if (packet.length < 8) return; // 헤더보다 작으면 무시

    // 1. 헤더 파싱 (Python의 struct.pack('>IHH')와 동일하게)
    final byteData = ByteData.sublistView(packet);
    final frameId = byteData.getUint32(0, Endian.big);
    final totalPackets = byteData.getUint16(4, Endian.big);
    final packetIndex = byteData.getUint16(6, Endian.big);

    // 실제 데이터 부분
    final chunkData = packet.sublist(8);

    // 2. 버퍼링
    if (!_buffer.containsKey(frameId)) {
      _buffer[frameId] = {};
      _totalPacketsInfo[frameId] = totalPackets;
    }
    _buffer[frameId]![packetIndex] = chunkData;

    // 3. 조립 완료 검사
    if (_buffer[frameId]!.length == totalPackets) {
      _reassembleFrame(frameId, totalPackets);
    }
  }

  void _reassembleFrame(int frameId, int totalCount) {
    // 순서대로 데이터 합치기
    final builder = BytesBuilder();
    for (int i = 0; i < totalCount; i++) {
      if (_buffer[frameId]!.containsKey(i)) {
        builder.add(_buffer[frameId]![i]!);
      } else {
        // 중간에 하나라도 빠졌으면.. 이 프레임은 버립니다. (UDP의 숙명)
        debugPrint("❌ Frame $frameId: Packet $i missing. Dropped.");
        _cleanup(frameId);
        return;
      }
    }

    try {
      String jsonString = utf8.decode(builder.toBytes());
      Map<String, dynamic> jsonData = json.decode(jsonString);

      // UI로 데이터 전송
      _frameStreamCtrl.add(jsonData);
      debugPrint("✅ Frame $frameId reassembled completely!");
    } catch (e) {
      debugPrint("Parsing Error: $e");
    }

    // 처리 완료된 데이터 삭제 (메모리 관리)
    _cleanup(frameId);
  }

  void _cleanup(int frameId) {
    _buffer.remove(frameId);
    _totalPacketsInfo.remove(frameId);

    // (선택사항) 너무 오래된 프레임 ID들도 가끔 청소해주는 로직 필요
  }

  void stop() {
    _socket?.close();
    _frameStreamCtrl.close();
  }
}
