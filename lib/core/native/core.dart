import 'stub.dart' if (dart.library.io) 'native.dart' as platform;

typedef Kernel = int Function(int, int, int, int, int);

final Kernel? _kernel = platform.bind();
bool get rustAvailable => _kernel != null;

int? evaluate(int op, int a, int b, [int c = 0, int d = 0]) {
  final f = _kernel;
  if (f == null || a < 0 || a > 0x7fffffff || b < 0 || b > 0x7fffffff ||
      c < 0 || c > 0x7fffffff || d < 0 || d > 0x7fffffff) {
    return null;
  }
  final value = f(op, a, b, c, d);
  return value < 0 ? null : value;
}

int monthDay(int original, int length) =>
    evaluate(1, original, length) ?? original.clamp(1, length);
