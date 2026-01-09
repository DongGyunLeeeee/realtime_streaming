import 'dart:math' as math;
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
  // 초기 카메라: 위에서 30도 각도로 내려다봄
  final _controller = DiTreDiController(
    rotationX: -30,
    rotationY: 0,
    userScale: 2.0,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black, // 우주 배경
      child: DiTreDiDraggable(
        controller: _controller,
        child: DiTreDi(
          figures: [
            // 1. [가이드] 동심원, 축, 글자(X, Y, Z)
            ..._buildGridAndAxes(),

            // 2. [센서] 납작한 직육면체 (얇은 판)
            ..._buildThinSensorBox(),

            // 3. [데이터] 점들
            ..._buildPoints(),
          ],
          controller: _controller,
          config: const DiTreDiConfig(supportZIndex: true, perspective: true),
        ),
      ),
    );
  }

  /// 센서를 "얇은 직육면체(PCB 보드)" 모양으로 그리기
  /// X축에서 보면(옆에서 보면) 얇은 선으로 보임
  List<Model3D> _buildThinSensorBox() {
    double w = 0.4; // 가로 폭 (중심 기준 +/- 0.4) -> 전체 0.8m
    double h = 0.4; // 높이 (중심 기준 +/- 0.4) -> 전체 0.8m
    double d = 0.05; // 두께 (중심 기준 +/- 0.05) -> 전체 10cm (매우 얇음)

    // 센서 중심 좌표 (App 좌표계: x=x, y=높이(z), z=거리(y))
    double cx = widget.sensorLocation.x;
    double cy = widget.sensorLocation.z;
    double cz = widget.sensorLocation.y;

    // 직육면체의 8개 꼭짓점 정의
    // (앞면 4개, 뒷면 4개)
    List<v.Vector3> corners = [
      v.Vector3(cx - w, cy - h, cz - d), // 0: 좌하단 (뒤)
      v.Vector3(cx + w, cy - h, cz - d), // 1: 우하단 (뒤)
      v.Vector3(cx + w, cy + h, cz - d), // 2: 우상단 (뒤)
      v.Vector3(cx - w, cy + h, cz - d), // 3: 좌상단 (뒤)
      v.Vector3(cx - w, cy - h, cz + d), // 4: 좌하단 (앞)
      v.Vector3(cx + w, cy - h, cz + d), // 5: 우하단 (앞)
      v.Vector3(cx + w, cy + h, cz + d), // 6: 우상단 (앞)
      v.Vector3(cx - w, cy + h, cz + d), // 7: 좌상단 (앞)
    ];

    List<Model3D> lines = [];
    Color color = Colors.orange;
    double thick = 3.0; // 선 두께

    // 12개의 모서리 연결
    // 뒷면 사각형
    lines.add(Line3D(corners[0], corners[1], width: thick, color: color));
    lines.add(Line3D(corners[1], corners[2], width: thick, color: color));
    lines.add(Line3D(corners[2], corners[3], width: thick, color: color));
    lines.add(Line3D(corners[3], corners[0], width: thick, color: color));
    // 앞면 사각형
    lines.add(Line3D(corners[4], corners[5], width: thick, color: color));
    lines.add(Line3D(corners[5], corners[6], width: thick, color: color));
    lines.add(Line3D(corners[6], corners[7], width: thick, color: color));
    lines.add(Line3D(corners[7], corners[4], width: thick, color: color));
    // 앞뒤 연결
    lines.add(Line3D(corners[0], corners[4], width: thick, color: color));
    lines.add(Line3D(corners[1], corners[5], width: thick, color: color));
    lines.add(Line3D(corners[2], corners[6], width: thick, color: color));
    lines.add(Line3D(corners[3], corners[7], width: thick, color: color));

    return lines;
  }

  List<Model3D> _buildGridAndAxes() {
    List<Model3D> figures = [];

    // ---------------------------------------------------------
    // A. 거리 가이드 (동심원 & 아치)
    // ---------------------------------------------------------
    const int maxDistance = 10;
    const int segments = 30;

    for (int r = 1; r <= maxDistance; r++) {
      // 1. 바닥면 반원 (거리/너비)
      List<v.Vector3> floorArcPoints = [];
      for (int i = 0; i <= segments; i++) {
        double theta = (math.pi / segments) * i - (math.pi / 2);
        double x = r * math.sin(theta);
        double z = r * math.cos(theta);
        floorArcPoints.add(v.Vector3(x, 0, z));
      }
      for (int i = 0; i < floorArcPoints.length - 1; i++) {
        figures.add(
          Line3D(
            floorArcPoints[i],
            floorArcPoints[i + 1],
            width: 1,
            // ignore: deprecated_member_use
            color: Colors.green.withOpacity(0.2),
          ),
        );
      }

      // 2. 높이 아치 (2m 마다)
      if (r % 2 == 0) {
        List<v.Vector3> skyArcPoints = [];
        for (int i = 0; i <= segments ~/ 2; i++) {
          double theta = (math.pi / 2) * (i / (segments / 2));
          double dist = r * math.cos(theta);
          double h = r * math.sin(theta);
          skyArcPoints.add(v.Vector3(0, h, dist));
        }
        for (int i = 0; i < skyArcPoints.length - 1; i++) {
          figures.add(
            Line3D(
              skyArcPoints[i],
              skyArcPoints[i + 1],
              width: 1,
              // ignore: deprecated_member_use
              color: Colors.blue.withOpacity(0.2),
            ),
          );
        }
      }
    }

    // ---------------------------------------------------------
    // B. 좌표축 (Labels Swapped!)
    // ---------------------------------------------------------
    // X축 (너비) - 빨강
    figures.add(
      Line3D(
        v.Vector3(-10, 0, 0),
        v.Vector3(10, 0, 0),
        width: 2,
        color: Colors.red,
      ),
    );
    // App Y축 (화면 위쪽) = 실제 데이터 Z (높이) - 파랑
    figures.add(
      Line3D(
        v.Vector3(0, 0, 0),
        v.Vector3(0, 10, 0),
        width: 2,
        color: Colors.blue,
      ),
    );
    // App Z축 (화면 깊이) = 실제 데이터 Y (거리) - 초록
    figures.add(
      Line3D(
        v.Vector3(0, 0, 0),
        v.Vector3(0, 0, 10),
        width: 2,
        color: Colors.green,
      ),
    );

    // 눈금
    for (int i = 1; i <= 10; i++) {
      double pos = i.toDouble();
      // 거리축 눈금
      figures.add(
        Line3D(
          v.Vector3(-0.2, 0, pos),
          v.Vector3(0.2, 0, pos),
          width: 2,
          color: Colors.white,
        ),
      );
      // 너비축 눈금
      figures.add(
        Line3D(
          v.Vector3(pos, -0.2, 0),
          v.Vector3(pos, 0.2, 0),
          width: 2,
          color: Colors.white,
        ),
      );
      figures.add(
        Line3D(
          v.Vector3(-pos, -0.2, 0),
          v.Vector3(-pos, 0.2, 0),
          width: 2,
          color: Colors.white,
        ),
      );
      // 높이축 눈금
      figures.add(
        Line3D(
          v.Vector3(-0.2, pos, 0),
          v.Vector3(0.2, pos, 0),
          width: 2,
          color: Colors.white,
        ),
      );
    }

    // ---------------------------------------------------------
    // C. 3D 텍스트 라벨 (사용자 요청 반영: Y와 Z 바꿈)
    // ---------------------------------------------------------
    // X축 끝 -> 'X' 표시
    figures.addAll(_drawCharX(v.Vector3(10.5, 0, 0), Colors.red));

    // App Y축(위쪽) 끝 -> 실제 데이터는 높이(Z)이므로 'Z' 표시 ★
    figures.addAll(_drawCharZ(v.Vector3(0, 10.5, 0), Colors.blue));

    // App Z축(깊이) 끝 -> 실제 데이터는 거리(Y)이므로 'Y' 표시 ★
    figures.addAll(_drawCharY(v.Vector3(0, 0, 10.5), Colors.green));

    return figures;
  }

  // 문자 'X' 그리기
  List<Line3D> _drawCharX(v.Vector3 pos, Color color) {
    double s = 0.5;
    return [
      Line3D(
        v.Vector3(pos.x - s, pos.y + s, pos.z),
        v.Vector3(pos.x + s, pos.y - s, pos.z),
        width: 2,
        color: color,
      ),
      Line3D(
        v.Vector3(pos.x - s, pos.y - s, pos.z),
        v.Vector3(pos.x + s, pos.y + s, pos.z),
        width: 2,
        color: color,
      ),
    ];
  }

  // 문자 'Y' 그리기 (거리축에 사용)
  List<Line3D> _drawCharY(v.Vector3 pos, Color color) {
    double s = 0.5;
    // Y 모양: 상단 V자와 하단 수직선
    return [
      // 왼쪽 위에서 중앙
      Line3D(
        v.Vector3(pos.x - s, pos.y + s, pos.z),
        v.Vector3(pos.x, pos.y, pos.z),
        width: 2,
        color: color,
      ),
      // 오른쪽 위에서 중앙
      Line3D(
        v.Vector3(pos.x + s, pos.y + s, pos.z),
        v.Vector3(pos.x, pos.y, pos.z),
        width: 2,
        color: color,
      ),
      // 중앙에서 아래
      Line3D(
        v.Vector3(pos.x, pos.y, pos.z),
        v.Vector3(pos.x, pos.y - s, pos.z),
        width: 2,
        color: color,
      ),
    ];
  }

  // 문자 'Z' 그리기 (높이축에 사용)
  List<Line3D> _drawCharZ(v.Vector3 pos, Color color) {
    double s = 0.5;
    return [
      // 상단 가로
      Line3D(
        v.Vector3(pos.x - s, pos.y + s, pos.z),
        v.Vector3(pos.x + s, pos.y + s, pos.z),
        width: 2,
        color: color,
      ),
      // 대각선 (우상 -> 좌하)
      Line3D(
        v.Vector3(pos.x + s, pos.y + s, pos.z),
        v.Vector3(pos.x - s, pos.y - s, pos.z),
        width: 2,
        color: color,
      ),
      // 하단 가로
      Line3D(
        v.Vector3(pos.x - s, pos.y - s, pos.z),
        v.Vector3(pos.x + s, pos.y - s, pos.z),
        width: 2,
        color: color,
      ),
    ];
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
          // 좌표 변환 유지: (x, z, y)
          v.Vector3(x * scale, z * scale, y * scale),
          color: Colors.lightGreenAccent,
          width: 4.0,
        ),
      );
    }
    return points3D;
  }
}
