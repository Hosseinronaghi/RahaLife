import 'dart:ffi';
import 'dart:io';

typedef _Native = Int32 Function(Int32, Int32, Int32, Int32, Int32);
typedef NativeCall = int Function(int, int, int, int, int);

NativeCall? bind() {
  try {
    final folder = File(Platform.resolvedExecutable).parent.path;
    const testPath = String.fromEnvironment('RAHA_CORE_TEST_PATH');
    final library = testPath.isNotEmpty ? DynamicLibrary.open(testPath)
        : Platform.isIOS || Platform.isMacOS ? DynamicLibrary.process()
        : Platform.isAndroid ? DynamicLibrary.open('libraha_core.so')
        : Platform.isWindows ? DynamicLibrary.open('$folder/raha_core.dll')
        : DynamicLibrary.open('$folder/lib/libraha_core.so');
    final call = library.lookupFunction<_Native, NativeCall>('raha_eval', isLeaf: true);
    if (call(0,0,0,0,0) == 110) return call;
  } on ArgumentError {
    // Older bundles and host-side widget tests retain the Dart implementation.
  }
  return null;
}
