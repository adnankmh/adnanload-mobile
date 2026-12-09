import 'package:flutter/material.dart';
import '../services/remote_zip_preview.dart';

class RemoteZipPreviewSheet extends StatefulWidget {
  final String url;
  final bool arabic;
  const RemoteZipPreviewSheet({super.key, required this.url, required this.arabic});

  @override
  State<RemoteZipPreviewSheet> createState() => _RemoteZipPreviewSheetState();
}

class _RemoteZipPreviewSheetState extends State<RemoteZipPreviewSheet> {
  late Future<ZipPreviewResult> result;
  String tr(String ar, String en) => widget.arabic ? ar : en;

  @override
  void initState() {
    super.initState();
    result = RemoteZipPreview.inspect(widget.url);
  }

  String formatSize(int bytes) {
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    var n = bytes.toDouble();
    var i = 0;
    while (n >= 1024 && i < units.length - 1) { n /= 1024; i++; }
    return '${n.toStringAsFixed(i == 0 ? 0 : 1)} ${units[i]}';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: widget.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .68,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(Icons.folder_zip_outlined, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(tr('محتويات الأرشيف', 'Archive contents'),
                  style: Theme.of(context).textTheme.titleLarge)),
                IconButton(onPressed: () => Navigator.pop(context),
                  tooltip: tr('إغلاق', 'Close'), icon: const Icon(Icons.close)),
              ]),
              Text(tr('معاينة الأسماء والأحجام فقط؛ لا يتم استخراج الملفات.',
                'Names and sizes only; no files are extracted.')),
              const SizedBox(height: 12),
              Expanded(child: FutureBuilder<ZipPreviewResult>(
                future: result,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(tr('قراءة فهرس الأرشيف…', 'Reading archive directory…')),
                    ]));
                  }
                  if (snapshot.hasError || !snapshot.hasData) {
                    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.info_outline, size: 38),
                      const SizedBox(height: 12),
                      Text(tr('المعاينة غير متاحة. تأكد من رابط ZIP مباشر يدعم التحميل الجزئي. لا تدعم المعاينة ZIP64 أو الفهارس الكبيرة أو التحويلات.',
                        'Preview unavailable. Use a direct ZIP URL with range support. ZIP64, large directories and redirects are not supported.'),
                        textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(onPressed: () => setState(() {
                        result = RemoteZipPreview.inspect(widget.url);
                      }), icon: const Icon(Icons.refresh), label: Text(tr('إعادة المحاولة', 'Retry'))),
                    ]));
                  }
                  final data = snapshot.data!;
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Card(child: Padding(padding: const EdgeInsets.all(14), child: Text(
                      '${tr('عدد العناصر', 'Entries')}: ${data.count}  •  ${tr('الحجم غير المضغوط', 'Uncompressed size')}: ${formatSize(data.totalSize)}'))),
                    if (data.count > data.entries.length)
                      Text(tr('عرض أول ${data.entries.length} عنصر', 'Showing first ${data.entries.length} entries')),
                    if (data.entries.isEmpty)
                      Expanded(child: Center(child: Text(tr('أرشيف فارغ', 'Empty archive'))))
                    else
                      Expanded(child: ListView.separated(
                        itemCount: data.entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final entry = data.entries[index];
                          return ListTile(
                            leading: Icon(entry.encrypted ? Icons.lock_outline :
                              entry.name.endsWith('/') ? Icons.folder_outlined : Icons.insert_drive_file_outlined),
                            title: Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(formatSize(entry.size)),
                          );
                        },
                      )),
                  ]);
                },
              )),
            ]),
          ),
        ),
      ),
    );
  }
}
