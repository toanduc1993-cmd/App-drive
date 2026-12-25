import 'dart:io';

import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

/// Xem ảnh phóng to: ảnh đã gửi lên máy chủ ([url]) hoặc ảnh vừa chụp còn trên máy ([file]).
class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, this.url, this.file, required this.title}) : assert(url != null || file != null);
  final String? url;
  final String? file;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
        key: const Key('photo-viewer'),
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(title), backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: PhotoView(imageProvider: file != null ? FileImage(File(file!)) : NetworkImage(url!) as ImageProvider),
      );
}
