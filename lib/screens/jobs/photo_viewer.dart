import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

/// Xem ảnh mốc bước phóng to.
class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, required this.url, required this.title});
  final String url;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(title), backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: PhotoView(imageProvider: NetworkImage(url)),
      );
}
