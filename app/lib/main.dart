import 'package:flutter/material.dart';

import 'app_state.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'order_page.dart';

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
      title: 'Taksi',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B6B4F)),
        useMaterial3: true,
      ),
      home: start,
    );
  }
}
