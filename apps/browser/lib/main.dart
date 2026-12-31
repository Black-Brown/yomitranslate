import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    hide SessionStorage;
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/storage/sqflite_session_storage.dart';
import 'features/tabs/data/tabs_controller.dart';

const String kAppVersion = '0.9.0-alpha.1+11';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // En Android el WebView utiliza su propio almacenamiento de cookies y
  // datos web; no se toca la validación de certificados TLS.
  if (defaultTargetPlatform == TargetPlatform.android) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(kDebugMode);
  }

  final storage = SqfliteSessionStorage();
  final tabsController = await TabsController.restore(storage: storage);

  runApp(BrowserApp(tabsController: tabsController, version: kAppVersion));
}
