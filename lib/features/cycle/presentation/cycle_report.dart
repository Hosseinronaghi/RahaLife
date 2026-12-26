import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:archive/archive.dart' show ZLibEncoder;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/localization/locale_formatters.dart';

// Rasterize the summary locally with Flutter's RTL shaper. No fonts, raw
// records, free text or metadata are sent to a service or kept in a temp file.
Future<Uint8List> cyclePdf(
  List<Map<String, Object?>> rows,
  Locale locale,
) async {
  final fa = locale.languageCode == 'fa';
  String t(String a, String b) => fa ? a : b;
  final pain = rows
      .map((e) => e['pain'])
      .whereType<num>()
      .where((v) => v >= 0 && v <= 10)
      .toList();
  final flow = rows
      .where((e) => e['flow'] is int && (e['flow'] as int) > 0)
      .length;
  final sorted =
      rows
          .map((r) => DateTime.tryParse('${r["id"]}'))
          .whereType<DateTime>()
          .toList()
        ..sort();
  final months = <String, List<Map<String, Object?>>>{};
  for (final row in rows) {
    final id = row['id'].toString();
    if (id.length == 10 && DateTime.tryParse(id) != null) {
      (months[id.substring(0, 7)] ??= []).add(row);
    }
  }
  final recent = months.keys.toList()..sort((a, b) => b.compareTo(a));
  final r = ui.PictureRecorder(), canvas = Canvas(r);
  const w = 1000, h = 1414;
  canvas.drawColor(Colors.white, BlendMode.src);
  void line(
    String s,
    double y, {
    double fs = 27,
    Color color = const Color(0xff20372f),
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: localizeDigits(s, locale),
        style: TextStyle(color: color, fontFamily: 'Vazirmatn', fontSize: fs),
      ),
      textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
      textAlign: TextAlign.start,
    )..layout(minWidth: 880, maxWidth: 880);
    painter.paint(canvas, Offset(60, y));
    painter.dispose();
  }

  line(t('گزارش ثبت روزانهٔ چرخه', 'Cycle journal summary'), 60, fs: 42);
  if (sorted.isNotEmpty) {
    line(
      '${primaryDateLabel(sorted.first, locale)}  –  ${primaryDateLabel(sorted.last, locale)}',
      145,
    );
  }
  line(
    t(
      'روزهای ثبت‌شده  ${rows.length}     •     روزهای خونریزی  $flow',
      'Recorded days  ${rows.length}     •     Bleeding days  $flow',
    ),
    221,
  );
  final mean = pain.isEmpty
      ? '—'
      : (pain.reduce((a, b) => a + b) / pain.length).toStringAsFixed(1);
  line(
    t(
      'میانگین شدت درد  $mean از ۱۰   ·   ${pain.length} ثبت',
      'Mean pain  $mean / 10   ·   ${pain.length} entries',
    ),
    275,
  );
  line(
    t(
      '۱۲ ماه اخیر دارای ثبت، به ترتیب ماه میلادی',
      'Last 12 recorded months, Gregorian',
    ),
    382,
    fs: 30,
  );
  int i = 0;
  for (final m in recent.take(12)) {
    final sub = months[m]!;
    final n = sub
        .where((e) => e['flow'] is int && (e['flow'] as int) > 0)
        .length;
    final y = 465.0 + i++ * 60;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(60, y + 39, 880 * n / 31, 6),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xffbb496b),
    );
    line(
      t(
        '$m     •     ${sub.length} روز ثبت     •     $n روز خونریزی',
        '$m     •     ${sub.length} logged     •     $n bleeding',
      ),
      y,
      fs: 22,
    );
  }
  line(
    t(
      'فقط بر پایهٔ موارد ثبت‌شده. روزهای خالی در محاسبهٔ میانگین وارد نشده‌اند.',
      'Only reported values are counted. Missing days are excluded.',
    ),
    1245,
    fs: 22,
  );
  line('Raha Life', 1310, fs: 20);
  final picture = r.endRecording(), image = await picture.toImage(w, h);
  final src = (await image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  ))!.buffer.asUint8List();
  image.dispose();
  picture.dispose();
  final rgb = Uint8List(w * h * 3);
  for (int j = 0, k = 0; j < src.length; j += 4) {
    rgb[k++] = src[j];
    rgb[k++] = src[j + 1];
    rgb[k++] = src[j + 2];
  }
  final compressed = const ZLibEncoder().encode(rgb);
  final out = BytesBuilder(copy: false), offsets = <int>[];
  void emit(String s) => out.add(ascii.encode(s));
  void object(String value) {
    offsets.add(out.length);
    emit('${offsets.length} 0 obj\n$value\nendobj\n');
  }

  emit('%PDF-1.4\n');
  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Count 1 /Kids [3 0 R] >>');
  object(
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /XObject << /Im 5 0 R >> >> /Contents 4 0 R >>',
  );
  const cmd = 'q 595 0 0 842 0 0 cm /Im Do Q';
  object('<< /Length ${cmd.length} >>\nstream\n$cmd\nendstream');
  offsets.add(out.length);
  emit(
    '5 0 obj\n<< /Type /XObject /Subtype /Image /Width $w /Height $h /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${compressed.length} >>\nstream\n',
  );
  out.add(compressed);
  emit('\nendstream\nendobj\n');
  final xref = out.length;
  emit('xref\n0 6\n0000000000 65535 f \n');
  for (final n in offsets) {
    emit('${n.toString().padLeft(10, "0")} 00000 n \n');
  }
  emit('trailer\n<< /Root 1 0 R /Size 6 >>\nstartxref\n$xref\n%%EOF\n');
  return out.takeBytes();
}

Future<void> exportSummary(
  BuildContext c,
  List<Map<String, Object?>> days,
) async {
  final locale = Localizations.localeOf(c), fa = locale.languageCode == 'fa';
  final yes = await showDialog<bool>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(fa ? 'ذخیرهٔ گزارش PDF؟' : 'Save PDF report?'),
      content: Text(
        fa
            ? 'فایل بدون رمز شامل بازهٔ انتخاب‌شده، آمار درد و خونریزی است. یادداشت‌ها و اطلاعات خصوصی دیگر در آن نمی‌آید.'
            : 'This unencrypted file includes dates and pain and bleeding statistics. Other details and notes are excluded.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(fa ? 'لغو' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(fa ? 'ذخیره' : 'Save'),
        ),
      ],
    ),
  );
  if (yes != true || !c.mounted) return;
  try {
    final bytes = await cyclePdf(days, locale);
    if (!c.mounted) return;
    await FilePicker.saveFile(fileName: 'Raha-Summary.pdf', bytes: bytes);
  } catch (_) {
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(
        SnackBar(
          content: Text(
            fa ? 'ذخیرهٔ گزارش انجام نشد' : 'Could not export summary',
          ),
        ),
      );
    }
  }
}
