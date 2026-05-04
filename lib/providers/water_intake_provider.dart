import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:myapp/models/user.dart';
import 'package:myapp/models/water_log.dart';
import 'package:myapp/providers/user_provider.dart';
import 'package:myapp/services/achievement_service.dart';
import 'package:myapp/services/streaks_service.dart';
import 'package:provider/provider.dart';

class WaterIntakeProvider with ChangeNotifier {
  final Box<WaterLog> waterLogBox = Hive.box<WaterLog>('water_logs');
  final StreaksService _streaksService = StreaksService();
  final AchievementService _achievementService =
      AchievementService(); // Instancia del servicio de logros
  double _dailyGoal = 2000; // Default goal
  double _recommendedGoal = 2000;
  DateTime _selectedDate = DateTime.now();
  User? _currentUser;

  WaterIntakeProvider(UserProvider? userProvider) {
    if (userProvider != null) {
      _updateUser(userProvider.user);
    }
  }

  DateTime get selectedDate => _selectedDate;
  double get dailyGoal => _dailyGoal;
  double get recommendedGoal => _recommendedGoal;

  void updateUser(UserProvider userProvider) {
    _updateUser(userProvider.user);
  }

  void _updateUser(User? user) {
    _currentUser = user;
    _recommendedGoal = _calculateRecommendedGoal(user);
    if (user?.waterGoal != null && user!.waterGoal! > 0) {
      _dailyGoal = user.waterGoal!;
    } else {
      _dailyGoal = _recommendedGoal;
    }
    notifyListeners();
  }

  double _calculateRecommendedGoal(User? user) {
    if (user == null) return 2000;
    if (user.weight <= 0) return 2000;

    final weightMl = user.weight * 35;
    final activityMultiplier = _activityMultiplier(user.activityLevel);
    final recommended = (weightMl * activityMultiplier).roundToDouble();
    return recommended.clamp(1500, 4000);
  }

  double _activityMultiplier(String activityLevel) {
    final level = activityLevel.toLowerCase().trim();
    switch (level) {
      case 'sedentary':
      case 'sedentaria':
      case 'sedentario':
        return 1.0;
      case 'light':
      case 'ligera':
      case 'ligero':
        return 1.05;
      case 'moderate':
      case 'moderada':
      case 'moderado':
        return 1.1;
      case 'active':
      case 'activa':
      case 'activo':
        return 1.2;
      case 'very_active':
      case 'muy activa':
      case 'muy activo':
        return 1.3;
      default:
        return 1.0;
    }
  }

  void setSelectedDate(DateTime date) {
    _selectedDate = date;
    notifyListeners();
  }

  void goToNextDay() {
    final nextDate = _selectedDate.add(const Duration(days: 1));
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    final nextDateOnly = DateTime(nextDate.year, nextDate.month, nextDate.day);

    // No permitir navegar a fechas futuras
    if (!nextDateOnly.isAfter(todayOnly)) {
      _selectedDate = nextDate;
      notifyListeners();
    }
  }

  void goToPreviousDay() {
    _selectedDate = _selectedDate.subtract(const Duration(days: 1));
    notifyListeners();
  }

  Future<void> addWaterLog(double amount) async {
    if (_currentUser == null) return;

    // Validar que la fecha no sea una fecha futura
    final today = DateTime.now();
    final selectedDateOnly =
        DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final todayOnly = DateTime(today.year, today.month, today.day);

    if (selectedDateOnly.isAfter(todayOnly)) {
      // No permitir registrar agua de fechas futuras
      print('No se permite registrar agua de fechas futuras');
      return;
    }

    final log = WaterLog(
      id: DateTime.now().toString(),
      userId: _currentUser!.id,
      amount: amount,
      timestamp: _selectedDate,
    );
    await waterLogBox.add(log);

    // Otorga XP por registrar agua
    _achievementService.grantExperience(5);

    // Actualiza logros relevantes
    _achievementService.updateProgress('first_water_log', 1);

    // CORRECTED: Pass the incremental amount, not the total.
    _achievementService.updateProgress('cum_water_10', amount.toInt(),
        cumulative: true);
    _achievementService.updateProgress('cum_water_1000', amount.toInt(),
        cumulative: true);

    notifyListeners();

    // Actualiza la racha de hidratación solo si es hoy o fecha pasada y se cumple la meta
    final totalTodayForStreak = getWaterIntakeForDate(_selectedDate);
    if (totalTodayForStreak >= _dailyGoal &&
        !selectedDateOnly.isAfter(todayOnly)) {
      await _streaksService.updateHydrationStreak(_selectedDate);
    }
  }

  void editWaterLog(WaterLog log, double newAmount) {
    log.amount = newAmount;
    log.save();
    notifyListeners();
  }

  void deleteWaterLog(WaterLog log) {
    log.delete();
    notifyListeners();
  }

  double getWaterIntakeForDate(DateTime date) {
    if (_currentUser == null) return 0;
    final logs = waterLogBox.values.where((log) {
      return log.userId == _currentUser!.id &&
          log.timestamp.year == date.year &&
          log.timestamp.month == date.month &&
          log.timestamp.day == date.day;
    });
    return logs.fold(0, (sum, log) => sum + log.amount);
  }

  List<WaterLog> getLogsForSelectedDate() {
    if (_currentUser == null) return [];
    final logs = waterLogBox.values.where((log) {
      return log.userId == _currentUser!.id &&
          log.timestamp.year == _selectedDate.year &&
          log.timestamp.month == _selectedDate.month &&
          log.timestamp.day == _selectedDate.day;
    }).toList();
    logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return logs;
  }

  void showEditGoalDialog(BuildContext context) {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final currentUser = userProvider.user;
    if (currentUser == null) return;

    final TextEditingController controller = TextEditingController(
      text: _dailyGoal.toInt().toString(),
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar Meta Diaria'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Meta (ml)'),
              autofocus: true,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Recomendada: ${_recommendedGoal.toInt()} ml',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              final updatedUser = currentUser.copyWith(
                waterGoal: _recommendedGoal,
              );
              userProvider.updateUser(updatedUser);
              Navigator.pop(context);
            },
            child: const Text('Usar recomendada'),
          ),
          TextButton(
            onPressed: () {
              final newGoal = double.tryParse(controller.text);
              if (newGoal != null && newGoal > 0) {
                final updatedUser = currentUser.copyWith(waterGoal: newGoal);
                userProvider.updateUser(updatedUser);
                Navigator.pop(context);
              }
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }
}
