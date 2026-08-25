import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poc_player_flutter/main.dart';

void main() {
  test('creates the video player app', () {
    expect(const VideoPlayerApp(), isA<Widget>());
  });
}
