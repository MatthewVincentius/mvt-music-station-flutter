import 'package:flutter/material.dart';

class MusicScrollPhysics extends BouncingScrollPhysics {
  final int speed;
  const MusicScrollPhysics(this.speed, {super.parent});

  @override
  MusicScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      MusicScrollPhysics(speed, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      super.applyPhysicsToUserOffset(position, offset * speed / 100);
}
