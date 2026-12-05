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

class TaxiApp extends StatefulWidget {
  const TaxiApp({super.key});

  @override
  State<TaxiApp> createState() => _TaxiAppState();
}

class _TaxiAppState extends State<TaxiApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeEpoch.addListener(_rebuild);
  }

  @override
  void dispose() {
    themeEpoch.removeListener(_rebuild);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Телефон переключили на тёмную тему, а у нас выбрано «как в системе».
  @override
  void didChangePlatformBrightness() {
    if (AppState.instance.themeMode == 'system') {
      AppState.instance.applyTheme();
      _rebuild();
    }
  }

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
      // Ключ меняется вместе с темой: так все экраны строятся заново в новых цветах.
      // Ключ меняется вместе с темой: так все экраны строятся заново в новых цветах.
      // Размер шрифта из настроек телефона ограничиваем (0,9–1,15): на Samsung с
      // «крупным шрифтом» кнопки раньше разъезжались и вылезали за экран.
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: 0.9,
        maxScaleFactor: 1.15,
        child: KeyedSubtree(
          key: ValueKey<bool>(Brand.dark),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: start,
    );
  }
}
