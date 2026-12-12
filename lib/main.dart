import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/kitchen_display_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.android);
  // No disk cache: a TV restarted while offline must show nothing, never
  // yesterday's board. (Must be set before the first Firestore call.)
  FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: false);
  runApp(const KitchenDisplayApp());
}

class KitchenDisplayApp extends StatelessWidget {
  const KitchenDisplayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Why Not Cafe — Kitchen Display',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const KitchenDisplayScreen(),
    );
  }
}
