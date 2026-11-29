import 'package:flutter/material.dart';

import 'app_state.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'order_page.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.instance.load();
  runApp(const TaxiApp());
}

class TaxiApp extends StatelessWidget {
  const TaxiApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    Widget start;
    if (!state.loggedIn) {
      start = const LoginPage();
    } else if (state.activeOrderId != null) {
      start = OrderPage(orderId: state.activeOrderId!);
    } else {
      start = const HomePage();
    }
    return MaterialApp(
      title: 'Tarvuz Taxi',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: start,
    );
  }
}
