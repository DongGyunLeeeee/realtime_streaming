import 'package:flutter/material.dart';
import 'package:ditredi/ditredi.dart';
import 'package:vector_math/vector_math_64.dart' as v;

class RadarVisualizer extends StatefulWidget {
  final List<dynamic> pointCloud;
  final v.Vector3 sensorLocation;

  const RadarVisualizer({
    super.key,
    required this.pointCloud,
    required this.sensorLocation,
  });

  @override
  State<RadarVisualizer> createState() => _RadarVisualizerState();
}

class _RadarVisualizerState extends State<RadarVisualizer> {
  // ★ [수정] 초기 카메라 각도 조정
  // rotationX: -30 (위에서 아래로 내려다보는 각도)
  final _controller = DiTreDiController(
    rotationX: -30,
    rotationY: 0, // 정면 바라보기
    userScale: 2.0, // 적당한 줌
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      child: DiTreDiDraggable(
        controller: _controller,
        child: DiTreDi(
          figures: [
            // 1. [좌표축] (축 방향을 바꿨으므로 선 그리는 좌표도 수정)

            // X축 (Red, 좌우) -> 변동 없음
            Line3D(
              v.Vector3(-10, 0, 0),
              v.Vector3(10, 0, 0),
              width: 1,
              // ignore: deprecated_member_use
              color: Colors.red.withOpacity(0.5),
            ),

            // Y축 (Green, 전방 거리) -> 화면의 깊이(Z) 방향으로 그림 ★
            Line3D(
              v.Vector3(0, 0, 0),
              v.Vector3(0, 0, 10),
              width: 1,
              // ignore: deprecated_member_use
              color: Colors.green.withOpacity(0.5),
            ),

            // Z축 (Blue, 높이) -> 화면의 위쪽(Y) 방향으로 그림 ★
            Line3D(
              v.Vector3(0, 0, 0),
              v.Vector3(0, 10, 0),
              width: 1,
              // ignore: deprecated_member_use
              color: Colors.blue.withOpacity(0.5),
            ),

            // 2. [센서 위치] (주황색 왕점)
            Point3D(
              // 센서 좌표도 변환해서 표시 (x, z, y 순서)
              v.Vector3(
                widget.sensorLocation.x,
                widget.sensorLocation.z, // 높이를 화면 Y축으로
                widget.sensorLocation.y, // 거리를 화면 Z축으로
              ),
              color: Colors.orangeAccent,
              width: 15.0,
            ),

            // 3. [데이터 포인트]
            ..._buildPoints(),
          ],
          controller: _controller,
          config: const DiTreDiConfig(supportZIndex: true, perspective: true),
        ),
      ),
    );
  }

  List<Point3D> _buildPoints() {
    final List<Point3D> points3D = [];
    const double scale = 1.0;

    for (var point in widget.pointCloud) {
      if (point is! List || point.length < 3) continue;

      double x = (point[0] as num).toDouble();
      double y = (point[1] as num).toDouble(); // 거리
      double z = (point[2] as num).toDouble(); // 높이

      points3D.add(
        Point3D(
          // ★ [핵심 수정] 좌표계 변환 (x, z, y)
          // ditredi에서는 두 번째 인자가 화면상 '위아래(Y)'입니다.
          // 따라서 데이터의 높이(z)를 여기에 넣어야 합니다.
          v.Vector3(
            x * scale,
            z * scale, // 데이터 높이(z) -> 화면 Y축 (위아래)
            y * scale, // 데이터 거리(y) -> 화면 Z축 (깊이)
          ),
          color: Colors.lightGreenAccent,
          width: 4.0,
        ),
      );
    }
    return points3D;
  }
}
