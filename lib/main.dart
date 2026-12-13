import 'package:flutter/material.dart';
import 'package:i_use_app/screens/dashboard_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '내가 쓰려고 만드는 앱',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
      home: const DashboardScreen(),
    );
  }
}
