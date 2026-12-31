import 'package:flutter/widgets.dart';
import 'package:coolquack_music/widgets/apple_lyrics/animation/spring.dart';
import 'package:coolquack_music/widgets/apple_lyrics/layout/lyric_layout.dart';

class LyricScrollController {
  LyricScrollController() {
    _posYSpring = Spring(
      mass: 1,
      stiffness: LyricLayout.posYSeekingStiffness,
      damping: LyricLayout.posYSeekingDamping,
      initialPosition: 0,
    );
  }

  late final Spring _posYSpring;

  double _viewportHeight = 0;

  int _currentLineIndex = -1;

  double _currentLineHeight = 0;

  double _currentLineTop = 0;

  bool _isUserScrolling = false;

  double _autoReturnRemainingMs = 0;

  bool _autoReturned = true;

  VoidCallback? onAutoReturn;

  bool _initialJumpDone = false;

  double _currentStiffness = LyricLayout.posYSeekingStiffness;

  double _currentDamping = LyricLayout.posYSeekingDamping;

  bool _cachedIsSeeking = false;
  int _cachedIntervalMs = -1;
  bool _cachedIsInterludeActive = false;

  double get viewportHeight => _viewportHeight;

  int get currentLineIndex => _currentLineIndex;

  bool get isUserScrolling => _isUserScrolling;

  bool get isWaitingForAutoReturn =>
      !_isUserScrolling && !_autoReturned && _autoReturnRemainingMs > 0;

  bool get isConverged =>
      !isUserScrolling && !isWaitingForAutoReturn && _posYSpring.isSettled;

  bool get isPosYSpringSettled => _posYSpring.isSettled;

  double get posY => _posYSpring.position;

  double get currentTarget => _posYSpring.target;

  double get currentStiffness => _currentStiffness;

  double get currentDamping => _currentDamping;

  void setViewportSize(Size size) {
    _viewportHeight = size.height;
  }

  void setCurrentLine(
    int index, {
    required bool isSeeking,
    required double lineHeight,
    int intervalMs = 0,
    double lineTop = -1,
    bool isInterludeActive = false,
    bool snap = false,
  }) {
    _currentLineIndex = index;
    _currentLineHeight = lineHeight;
    _currentLineTop = lineTop >= 0 ? lineTop : index * lineHeight;
    _applySpringParams(isSeeking, intervalMs, isInterludeActive);

    if (!_isUserScrolling && _autoReturned) {
      final double targetY = targetYForLine(
        index,
        lineHeight,
        lineTop: lineTop,
      );
      if (snap && _viewportHeight > 0) {
        _initialJumpDone = true;
        _posYSpring.setPosition(targetY, 0);
      } else if (!_initialJumpDone && _viewportHeight > 0) {
        _initialJumpDone = true;
        _posYSpring.setPosition(targetY, 0);
      } else {
        _posYSpring.setTarget(targetY);
      }
    }
  }

  void resetInitialJump() {
    _initialJumpDone = false;
  }

  void _applySpringParams(
    bool isSeeking,
    int intervalMs, [
    bool isInterludeActive = false,
  ]) {
    if (isSeeking == _cachedIsSeeking &&
        intervalMs == _cachedIntervalMs &&
        isInterludeActive == _cachedIsInterludeActive) {
      return;
    }
    _cachedIsSeeking = isSeeking;
    _cachedIntervalMs = intervalMs;
    _cachedIsInterludeActive = isInterludeActive;

    if (isSeeking) {
      _currentStiffness = LyricLayout.posYSeekingStiffness;
      _currentDamping = LyricLayout.posYSeekingDamping;
    } else if (isInterludeActive) {
      _currentStiffness = 40;
      _currentDamping = 10;
    } else {
      _currentStiffness = LyricLayout.posYNormalStiffness(intervalMs);
      _currentDamping = LyricLayout.posYNormalDamping(_currentStiffness);
    }
    _posYSpring.setParams(
      mass: 1,
      stiffness: _currentStiffness,
      damping: _currentDamping,
    );
  }

  double targetYForLine(
    int lineIndex,
    double lineHeight, {
    double lineTop = -1,
  }) {
    final double top = lineTop >= 0 ? lineTop : lineIndex * lineHeight;
    return -(top +
        lineHeight / 2 -
        _viewportHeight * LyricLayout.alignPosition);
  }

  void onUserScroll(double delta) {
    _posYSpring.setPosition(_posYSpring.position + delta, 0);
    _isUserScrolling = true;
    _autoReturnRemainingMs = LyricLayout.autoReturnMs.toDouble();
    _autoReturned = false;
  }

  void onUserWheelScroll(double delta) {
    _posYSpring.setTarget(_posYSpring.target + delta);
    _autoReturnRemainingMs = LyricLayout.autoReturnMs.toDouble();
    _autoReturned = false;
  }

  void onUserScrollEnd({double velocity = 0}) {
    _isUserScrolling = false;

    final double inertiaDistance = (velocity * 0.3).clamp(-300.0, 300.0);
    if (inertiaDistance.abs() > 5) {
      final double currentPos = _posYSpring.position;
      _posYSpring.setPosition(currentPos, velocity);
      _posYSpring.setTarget(currentPos + inertiaDistance);
    }

    if (!_autoReturned) {
      _autoReturnRemainingMs = LyricLayout.autoReturnMs.toDouble();
    }
  }

  void resumeFollowNow() {
    _isUserScrolling = false;
    _autoReturnRemainingMs = 0;
    _autoReturned = true;
  }

  bool tick(double dt) {
    if (!_isUserScrolling && !_autoReturned && _autoReturnRemainingMs > 0) {
      _autoReturnRemainingMs -= dt * 1000;
      if (_autoReturnRemainingMs <= 0) {
        _autoReturnRemainingMs = 0;
        _returnToCurrentLine();
      }
    }

    _posYSpring.tick(dt);
    return !_posYSpring.isSettled;
  }

  void _returnToCurrentLine() {
    _autoReturned = true;
    onAutoReturn?.call();
    if (_currentLineIndex < 0 || _currentLineHeight <= 0) return;
    final double targetY = targetYForLine(
      _currentLineIndex,
      _currentLineHeight,
      lineTop: _currentLineTop,
    );
    _posYSpring.setTarget(targetY);
  }

  bool isClickGesture(double totalDelta) {
    return totalDelta.abs() < LyricLayout.clickThresholdPx;
  }

  void setSeekingMode(bool isSeeking) {
    _applySpringParams(isSeeking, 0, false);
  }

  void dispose() {
    _currentLineIndex = -1;
    _viewportHeight = 0;
    _currentLineHeight = 0;
    _currentLineTop = 0;
    _autoReturned = true;
    _autoReturnRemainingMs = 0;
    _initialJumpDone = false;
  }
}
