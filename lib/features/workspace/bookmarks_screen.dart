import 'dart:typed_data';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_provider.dart';
import '../../core/persistence/drift_entity_repository.dart';
import 'record_editor.dart';
import '../search/presentation/global_search_screen.dart' show normalizeSearch;

class BookmarksScreen extends ConsumerStatefulWidget {
  const BookmarksScreen({super.key});
  @override
  ConsumerState<BookmarksScreen> createState() => _BookmarksState();
}

class _BookmarksState extends ConsumerState<BookmarksScreen> {
  String query = '';
  bool starred = false;
  late final stream = (appDatabase.select(appDatabase.entityDocuments)
        ..where((e) => e.entityType.equals('bookmark'))
        ..where((e) => e.deletedAt.isNull()))
      .watch().map((rows) => rows
          .map((row) => Map<String, Object?>.from(jsonDecode(row.payloadJson) as Map))
          .where((row) => row['archived'] != true).toList());

  Future<void> _import(BuildContext c) async {
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final text = utf8.decode(await file.readAsBytes());
    final links = RegExp(
      r'<a\b[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(text);
    final repository = DriftEntityRepository();
    final existing = await repository.loadAll('bookmark');
    final urls = existing.map((e) => e['url'].toString()).toSet();
    var count = 0;
    for (final link in links) {
      final url = link[1]!.replaceAll('&amp;', '&');
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !['http', 'https'].contains(uri.scheme) ||
          !urls.add(url)) {
        continue;
      }
      await repository.upsert('bookmark', {
        'id': const Uuid().v4(),
        'title': link[2]!.replaceAll(RegExp('<[^>]+>'), ''),
        'url': url,
        'folder': 'Imported',
        'archived': false,
      });
      count++;
    }
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(
        SnackBar(
          content: Text(
            '$count ${tr(c, 'نشانک وارد شد', 'bookmarks imported')}',
          ),
        ),
      );
    }
  }

  Future<void> _export() async {
    final rows = await DriftEntityRepository().loadAll('bookmark');
    const escape = HtmlEscape();
    final html =
        '<!DOCTYPE NETSCAPE-Bookmark-file-1><META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8"><TITLE>Raha Bookmarks</TITLE><DL><p>${rows.map((e) => '<DT><A HREF="${escape.convert(e['url'].toString())}">${escape.convert(e['title'].toString())}</A>').join('\n')}</DL>';
    await FilePicker.saveFile(
      fileName: 'Raha-Bookmarks.html',
      bytes: Uint8List.fromList(utf8.encode(html)),
    );
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(tr(c, 'نشانک‌ها', 'Bookmarks')),
      actions: [
        IconButton(
          tooltip: tr(c, 'ورود HTML', 'Import HTML'),
          onPressed: () => _import(c),
          icon: const Icon(Icons.file_open_outlined),
        ),
        IconButton(
          tooltip: tr(c, 'خروجی HTML', 'Export HTML'),
          onPressed: _export,
          icon: const Icon(Icons.download_outlined),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton(
      onPressed: () => editRecord(c, ref, 'bookmark', {
        'id': const Uuid().v4(),
        'title': '',
        'url': 'https://',
        'folder': '',
      }),
      child: const Icon(Icons.add),
    ),
    body: StreamBuilder(
      stream: stream,
      builder: (c, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(tr(c, 'خواندن نشانک‌ها انجام نشد', 'Could not load bookmarks')));
        }
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snapshot.data!.where((row) =>
            (!starred || row['starred'] == true) && (query.isEmpty ||
            normalizeSearch('${row['title']} ${row['folder'] ?? ''} ${row['url']}').contains(query))).toList();
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          itemCount: rows.length + 1,
          itemBuilder: (c, i) {
            if (i == 0) {
              return Column(children: [
                TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search),
                    hintText: tr(c, 'عنوان، پوشه یا نشانی', 'Title, folder or URL')),
                  onChanged: (v) => setState(() => query = normalizeSearch(v)),
                ),
                FilterChip(label: Text(tr(c, 'ستاره‌دار', 'Starred')), selected: starred,
                    onSelected: (v) => setState(() => starred = v)),
                if (rows.isEmpty) Text(tr(c, 'نشانکی پیدا نشد', 'No bookmarks found')),
              ]);
            }
            final data = rows[i - 1];
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: IconButton(
                  tooltip: tr(c, 'تغییر ستاره', 'Toggle star'),
                  icon: Icon(data['starred'] == true ? Icons.star_rounded : Icons.star_outline),
                  onPressed: () async {
                    try {
                      await DriftEntityRepository().updateFromSnapshot('bookmark',
                          {...data, 'starred': data['starred'] != true}, data);
                    } catch (_) {
                      if (c.mounted) {
                        ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                          content: Text(tr(c, 'تغییر ذخیره نشد', 'Change not saved')),
                        ));
                      }
                    }
                  },
                ),
                title: Text(data['title'].toString()),
                subtitle: Text('${data['folder'] ?? ''}\n${data['url']}'),
                isThreeLine: true,
                onTap: () async {
                  final uri = Uri.tryParse(data['url'].toString());
                  if (uri == null ||
                      !['http', 'https'].contains(uri.scheme) ||
                      uri.host.isEmpty) {
                    return;
                  }
                  try {
                    if (!await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    )) {
                      throw StateError('Unable to open link');
                    }
                  } catch (e) {
                    if (c.mounted) {
                      ScaffoldMessenger.of(
                        c,
                      ).showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
                trailing: IconButton(
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => recordActions(c, ref, 'bookmark', data),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
