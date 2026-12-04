import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

class ClassroomPdf extends StatefulWidget {
  const ClassroomPdf(this.bytes, this.title, {super.key});

  final Uint8List bytes;
  final String title;

  @override
  State<ClassroomPdf> createState() => _ClassroomPdfState();
}

class _ClassroomPdfState extends State<ClassroomPdf> {
  late final String _url = web.URL.createObjectURL(
    web.Blob(
      [widget.bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/pdf'),
    ),
  );

  @override
  void dispose() {
    web.URL.revokeObjectURL(_url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      frame
        ..title = widget.title
        ..src = _url;
      frame.style
        ..width = '100%'
        ..height = '100%'
        ..border = '0';
    },
  );
}
