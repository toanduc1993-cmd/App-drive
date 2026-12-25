import '../../config/app_config.dart';

/// URL ảnh server trả dạng tương đối "/attachments/..." → ghép host của backend.
String absoluteUrl(String url) {
  if (url.startsWith('http')) return url;
  final base = Uri.parse(AppConfig.instance.baseUrl);
  return '${base.scheme}://${base.authority}$url';
}
