import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

/// Rasterize the supplied vector at native density. Run with flutter test tool/icons.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('compile original launcher artwork', () async {
    final picture = await vg.loadPicture(
      SvgStringLoader(
        await File('assets/logo/Adaptive_icon.svg').readAsString(),
      ),
      null,
    );
    Future<void> render(String path, int size, {bool opaque = false}) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      if (opaque) {
        canvas.drawColor(const Color(0xffFCE17B), BlendMode.src);
      }
      canvas.scale(size / picture.size.width);
      canvas.drawPicture(picture.picture);
      final frame = recorder.endRecording();
      final result = await frame.toImage(size, size);
      final bytes = await result.toByteData(
        format: ImageByteFormat.rawStraightRgba,
      );
      final bitmap = im.Image.fromBytes(
        width: size,
        height: size,
        bytes: bytes!.buffer,
        numChannels: 4,
      );
      await File(path).writeAsBytes(
        im.encodePng(opaque ? bitmap.convert(numChannels: 3) : bitmap),
      );
      result.dispose();
      frame.dispose();
    }

    for (final e in {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    }.entries) {
      await render(
        'android/app/src/main/res/mipmap-${e.key}/ic_launcher.png',
        e.value,
      );
    }
    const base = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final manifest = jsonDecode(
      await File('$base/Contents.json').readAsString(),
    );
    for (final item in manifest['images']) {
      final size =
          double.parse(item['size'].split('x')[0]) *
          int.parse(item['scale'][0]);
      await render('$base/${item['filename']}', size.round(), opaque: true);
    }
    picture.picture.dispose();
  });
}
