import 'dart:math';

class Spring {
  double _mass;

  double _damping;

  double _stiffness;

  double _position;

  double _velocity;

  double _target;

  double _fromPosition;

  double _fromVelocity;

  double _elapsedTime;

  bool _settled;

  static const double _settleThreshold = 0.01;

  static const double _maxStepTime = 0.016;

  Spring({
    double mass = 1,
    double damping = 20,
    double stiffness = 100,
    double initialPosition = 0,
  }) : _mass = mass,
       _damping = damping,
       _stiffness = stiffness,
       _position = initialPosition,
       _target = initialPosition,
       _velocity = 0,
       _fromPosition = initialPosition,
       _fromVelocity = 0,
       _elapsedTime = 0,
       _settled = true;

  double get position => _position;

  double get velocity => _velocity;

  double get target => _target;

  double get acceleration {
    final double displacement = _position - _target;
    return (-_stiffness * displacement - _damping * _velocity) / _mass;
  }

  bool get isSettled {
    if (!_settled) return false;
    return (_position - _target).abs() < _settleThreshold &&
        _velocity.abs() < _settleThreshold &&
        acceleration.abs() < _settleThreshold;
  }

  void setPosition(double position, double velocity) {
    _position = position;
    _velocity = velocity;
    _target = position;
    _fromPosition = position;
    _fromVelocity = velocity;
    _elapsedTime = 0;

    _settled = velocity.abs() < 1e-9;
  }

  void setTarget(double target) {
    if ((target - _target).abs() < 1e-9 && _settled) return;
    _target = target;
    _resetSolver();
  }

  void setParams({double? mass, double? damping, double? stiffness}) {
    if (mass != null) _mass = mass;
    if (damping != null) _damping = damping;
    if (stiffness != null) _stiffness = stiffness;

    if (!_settled) {
      _resetSolver();
    }
  }

  void reset() {
    _position = 0;
    _velocity = 0;
    _target = 0;
    _fromPosition = 0;
    _fromVelocity = 0;
    _elapsedTime = 0;
    _settled = true;
  }

  void tick(double dt) {
    if (_settled) return;
    if (dt <= 0) return;

    double remaining = dt;
    while (remaining > 0 && !_settled) {
      final double step = remaining > _maxStepTime ? _maxStepTime : remaining;
      _elapsedTime += step;
      _solveAt(_elapsedTime);
      remaining -= step;

      if ((_position - _target).abs() < _settleThreshold &&
          _velocity.abs() < _settleThreshold &&
          acceleration.abs() < _settleThreshold) {
        _position = _target;
        _velocity = 0;
        _settled = true;
      }
    }
  }

  void _resetSolver() {
    _fromPosition = _position;
    _fromVelocity = _velocity;
    _elapsedTime = 0;
    _settled = false;
  }

  void _solveAt(double t) {
    final double from = _fromPosition;
    final double vel = _fromVelocity;
    final double to = _target;
    final double m = _mass;
    final double c = _damping;
    final double k = _stiffness;

    final double delta = to - from;

    final double discriminant = 4 * m * k - c * c;

    if (delta.abs() < 1e-12 && vel.abs() < 1e-12) {
      _position = to;
      _velocity = 0;
      return;
    }

    if (discriminant.abs() < 1e-9) {
      final double af = sqrt(k / m);
      final double dm = -af;
      final double leftover = -dm * delta - vel;
      final double e = exp(dm * t);
      _position = to - (delta + t * leftover) * e;

      _velocity = -e * (leftover + (delta + t * leftover) * dm);
    } else if (discriminant > 0) {
      final double dampingFrequency = sqrt(discriminant);
      final double dfm = 0.5 * dampingFrequency / m;
      final double dm = -0.5 * c / m;
      final double leftover = (c * delta - 2 * m * vel) / dampingFrequency;
      final double e = exp(dm * t);
      final double cosT = cos(dfm * t);
      final double sinT = sin(dfm * t);
      _position = to - e * (delta * cosT + leftover * sinT);

      _velocity =
          -e *
          (dm * (delta * cosT + leftover * sinT) +
              dfm * (-delta * sinT + leftover * cosT));
    } else {
      final double dampingFrequency = sqrt(-discriminant);
      final double dfm = 0.5 * dampingFrequency / m;
      final double dm = -0.5 * c / m;
      final double r1 = dm + dfm;
      final double r2 = dm - dfm;

      final double a = (vel + r2 * delta) / (2 * dfm);
      final double b = -delta - a;
      final double er1 = exp(r1 * t);
      final double er2 = exp(r2 * t);
      _position = to + a * er1 + b * er2;
      _velocity = a * r1 * er1 + b * r2 * er2;
    }
  }
}
