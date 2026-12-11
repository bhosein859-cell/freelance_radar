import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FreelanceRadarApp());
}

class FreelanceRadarApp extends StatelessWidget {
  const FreelanceRadarApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'رادار فریلنسر',
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa'),
        supportedLocales: const [Locale('fa'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
          scaffoldBackgroundColor: const Color(0xFFF5F7F7),
          appBarTheme: const AppBarTheme(centerTitle: false, backgroundColor: Color(0xFFF5F7F7)),
        ),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: HomeScreen(),
        ),
      );
}
