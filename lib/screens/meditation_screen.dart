import 'package:flutter/material.dart';
import 'package:myapp/screens/meditation_history_view.dart';
import 'package:myapp/screens/meditation_today_view.dart';
import 'package:myapp/widgets/sub_tab_bar.dart';

class MeditationScreen extends StatelessWidget {
  const MeditationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Meditación'),
          bottom: const SubTabBar(
            tabs: [
              Tab(icon: Icon(Icons.today), text: 'Meditación hoy'),
              Tab(icon: Icon(Icons.history), text: 'Historial'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            MeditationTodayView(),
            MeditationHistoryView(),
          ],
        ),
      ),
    );
  }
}
