import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/ui_kit.dart';

/// Nội dung bài viết dạng HTML (soạn bằng TinyMCE trên web admin).
/// Style khớp bộ chữ của app; ảnh trong bài co theo bề ngang; link mở trình duyệt ngoài.
class _RichBody extends StatelessWidget {
  const _RichBody({required this.html});
  final String html;

  @override
  Widget build(BuildContext context) {
    return Html(
      data: html,
      style: {
        'body': Style(margin: Margins.zero, padding: HtmlPaddings.zero),
        '*': Style(
          fontFamily: AppTheme.manrope(size: 15).fontFamily,
          fontSize: FontSize(15),
          lineHeight: const LineHeight(1.6),
          color: AppColors.ink,
        ),
        'p': Style(margin: Margins.only(bottom: 10)),
        'ul': Style(margin: Margins.only(bottom: 10, left: 18), padding: HtmlPaddings.zero),
        'ol': Style(margin: Margins.only(bottom: 10, left: 18), padding: HtmlPaddings.zero),
        'li': Style(margin: Margins.only(bottom: 4)),
        'h1': Style(fontSize: FontSize(20), fontWeight: FontWeight.w800, margin: Margins.only(bottom: 8)),
        'h2': Style(fontSize: FontSize(18), fontWeight: FontWeight.w800, margin: Margins.only(bottom: 8)),
        'h3': Style(fontSize: FontSize(16), fontWeight: FontWeight.w700, margin: Margins.only(bottom: 6)),
        'a': Style(color: AppColors.brand, textDecoration: TextDecoration.underline),
        'table': Style(border: Border.all(color: AppColors.line)),
        'td': Style(padding: HtmlPaddings.all(6), border: Border.all(color: AppColors.line)),
        'th': Style(padding: HtmlPaddings.all(6), fontWeight: FontWeight.w700),
      },
      onLinkTap: (url, _, __) async {
        if (url == null || url.isEmpty) return;
        final uri = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
        if (uri != null && await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
    );
  }
}

/// PRM — Chi tiết bài viết khuyến mại. Nội dung soạn bằng rich-text trên web admin,
/// app render HTML để giữ đúng định dạng (đậm, danh sách, ảnh, link).
class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({super.key, required this.postId, this.title});
  final int postId;
  final String? title;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(memberApiProvider).postDetail(widget.postId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: Column(
        children: [
          SubHeader(title: widget.title?.isNotEmpty == true ? widget.title! : 'Khuyến mãi'),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) return ErrorView(message: '${snap.error}');
                final p = snap.data ?? const {};
                final img = (p['image_url'] ?? '').toString();
                // Ưu tiên HTML gốc (giữ định dạng người soạn nhập); server cũ chỉ có body_text.
                final html = (p['body'] ?? '').toString().trim();
                final bodyText = (p['body_text'] ?? '').toString();
                final summary = (p['summary'] ?? '').toString();
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (img.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: CachedNetworkImage(
                          imageUrl: img,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    if (img.isNotEmpty) const SizedBox(height: 16),
                    Text('${p['title'] ?? ''}', style: AppTheme.sora(size: 21, weight: FontWeight.w800, height: 1.3)),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(summary, style: AppTheme.manrope(size: 15, color: AppColors.secondary, height: 1.5)),
                    ],
                    if (html.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _RichBody(html: html),
                    ] else if (bodyText.isNotEmpty) ...[
                      // Dự phòng: server chưa trả HTML gốc.
                      const SizedBox(height: 16),
                      Text(bodyText, style: AppTheme.manrope(size: 15, height: 1.6)),
                    ],
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
