// Ghi cấu hình Firebase vào env/<env>.json từ file tải về Firebase console (SPEC app §4.7).
//
//   dart run tool/firebase_env.dart <lab|staging|prod> <google-services.json> [GoogleService-Info.plist]
//
// Giữ nguyên các khoá khác trong file env (URL backend...). App đọc qua --dart-define-from-file
// (scripts/build.sh, scripts/run.sh) — không cần google-services.json trong android/.
import 'dart:convert';
import 'dart:io';

const packageName = 'vn.xeca.khovan.driver';
const envs = ['lab', 'staging', 'prod'];

Never fail(String msg) {
  stderr.writeln('firebase_env: $msg');
  exit(1);
}

Map<String, String> fromGoogleServices(String path) {
  final j = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final info = j['project_info'] as Map<String, dynamic>? ?? const {};
  final clients = (j['client'] as List? ?? const []).cast<Map<String, dynamic>>();
  final client = clients.where((c) => c['client_info']?['android_client_info']?['package_name'] == packageName).firstOrNull;
  if (client == null) fail('$path không có app Android "$packageName" — thêm app đúng package trên Firebase console rồi tải lại');
  final keys = (client['api_key'] as List? ?? const []).cast<Map<String, dynamic>>();
  final out = {
    'FIREBASE_PROJECT_ID': '${info['project_id'] ?? ''}',
    'FIREBASE_SENDER_ID': '${info['project_number'] ?? ''}',
    'FIREBASE_API_KEY': keys.isEmpty ? '' : '${keys.first['current_key'] ?? ''}',
    'FIREBASE_ANDROID_APP_ID': '${client['client_info']?['mobilesdk_app_id'] ?? ''}',
  };
  final missing = out.entries.where((e) => e.value.isEmpty).map((e) => e.key);
  if (missing.isNotEmpty) fail('$path thiếu ${missing.join(', ')}');
  return out;
}

String iosAppId(String path) {
  final m = RegExp(r'<key>GOOGLE_APP_ID</key>\s*<string>([^<]+)</string>').firstMatch(File(path).readAsStringSync());
  if (m == null) fail('$path không có GOOGLE_APP_ID');
  return m.group(1)!;
}

void main(List<String> args) {
  if (args.length < 2 || !envs.contains(args[0])) {
    fail('dùng: dart run tool/firebase_env.dart <${envs.join('|')}> <google-services.json> [GoogleService-Info.plist]');
  }
  final env = args[0];
  final values = fromGoogleServices(args[1]);
  if (args.length > 2) values['FIREBASE_IOS_APP_ID'] = iosAppId(args[2]);

  final file = File('env/$env.json');
  final Map<String, dynamic> current = file.existsSync()
      ? jsonDecode(file.readAsStringSync()) as Map<String, dynamic>
      : (jsonDecode(File('env/example.json').readAsStringSync()) as Map<String, dynamic>)..remove('_comment');
  if (current['FIREBASE_PROJECT_ID'] != null && '${current['FIREBASE_PROJECT_ID']}'.isNotEmpty &&
      current['FIREBASE_PROJECT_ID'] != values['FIREBASE_PROJECT_ID']) {
    stdout.writeln('Lưu ý: env/$env.json đổi project ${current['FIREBASE_PROJECT_ID']} → ${values['FIREBASE_PROJECT_ID']}');
  }
  current.addAll(values);
  file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(current)}\n');
  stdout.writeln('Đã ghi env/$env.json — project ${values['FIREBASE_PROJECT_ID']}'
      '${values.containsKey('FIREBASE_IOS_APP_ID') ? ' (Android + iOS)' : ' (Android)'}');
  if (env == 'prod' && values['FIREBASE_PROJECT_ID']!.contains(RegExp('uat|test|dev|staging'))) {
    stdout.writeln('CẢNH BÁO: env prod đang dùng project "${values['FIREBASE_PROJECT_ID']}" — nên tách project production riêng.');
  }
}
