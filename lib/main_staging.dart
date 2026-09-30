import 'bootstrap.dart';
import 'config/app_config.dart';

/// Entrypoint build cứng môi trường STAGING: `scripts/build.sh staging`.
Future<void> main() => bootstrap(Environment.staging);
