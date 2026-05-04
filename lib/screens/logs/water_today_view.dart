import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:myapp/models/water_log.dart';
import 'package:myapp/models/reminder.dart';
import 'package:myapp/providers/user_provider.dart';
import 'package:myapp/providers/water_intake_provider.dart';
import 'package:myapp/services/notification_service.dart';
import 'package:myapp/services/foreground_reminder_service.dart';
import 'package:myapp/services/time_format_service.dart';
import 'package:myapp/widgets/dashboard/aquarium_widget.dart';
import 'package:myapp/widgets/empty_state_widget.dart';
import 'package:provider/provider.dart';

class WaterTodayView extends StatelessWidget {
  const WaterTodayView({super.key});

  static const String _waterViewModeKey = 'water_view_mode';
  static const String _waterViewAquarium = 'aquarium';
  static const String _waterViewSimple = 'simple';
  static const String _waterCupSizeKey = 'water_cup_size_ml';
  static const String _waterReminderEnabledKey = 'water_reminders_enabled';
  static const String _waterReminderStartKey = 'water_reminder_start_min';
  static const String _waterReminderEndKey = 'water_reminder_end_min';
  static const String _waterReminderId = 'water_reminder';

  String _viewLabel(String mode) {
    switch (mode) {
      case _waterViewAquarium:
        return 'Pecera';
      case _waterViewSimple:
        return 'Vista simple';
      default:
        return 'Pecera';
    }
  }

  void _showViewModeDialog(BuildContext context, Box settingsBox) {
    final current = settingsBox.get(_waterViewModeKey,
        defaultValue: _waterViewAquarium) as String;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Visualización de agua'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<String>(
              value: _waterViewAquarium,
              groupValue: current,
              title: const Text('Pecera'),
              onChanged: (value) {
                if (value == null) return;
                settingsBox.put(_waterViewModeKey, value);
                Navigator.pop(context);
              },
            ),
            RadioListTile<String>(
              value: _waterViewSimple,
              groupValue: current,
              title: const Text('Simple'),
              onChanged: (value) {
                if (value == null) return;
                settingsBox.put(_waterViewModeKey, value);
                Navigator.pop(context);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  void _showAddWaterDialog(BuildContext context, WaterIntakeProvider provider) {
    final TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Añadir Agua'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Cantidad (ml)'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              final amount = double.tryParse(controller.text);
              if (amount != null && amount > 0) {
                provider.addWaterLog(amount);
                Navigator.pop(context);
              }
            },
            child: const Text('Añadir'),
          ),
        ],
      ),
    );
  }

  int _calculateGlassCount(double goal, int cupSize) {
    if (goal <= 0 || cupSize <= 0) return 0;
    return (goal / cupSize).ceil();
  }

  int _calculateWindowMinutes(int startMinutes, int endMinutes) {
    if (endMinutes > startMinutes) {
      return endMinutes - startMinutes;
    }
    return (24 * 60) - startMinutes + endMinutes;
  }

  int _calculateRepeatMinutes(int glassCount, int windowMinutes) {
    if (glassCount <= 1 || windowMinutes <= 0) return 0;
    final raw = (windowMinutes / glassCount).floor();
    if (raw < 15) return 15;
    return raw;
  }

  TimeOfDay _minutesToTimeOfDay(int minutes) {
    final h = (minutes ~/ 60) % 24;
    final m = minutes % 60;
    return TimeOfDay(hour: h, minute: m);
  }

  int _timeOfDayToMinutes(TimeOfDay time) => time.hour * 60 + time.minute;

  String _formatInterval(int minutes) {
    if (minutes <= 0) return 'Sin repeticion';
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    if (mins == 0) return '$hours h';
    return '$hours h $mins min';
  }

  String _getNextWaterNotificationTime(
      int startMinutes, int endMinutes, int repeatMinutes) {
    final now = DateTime.now();
    final currentMinutes = now.hour * 60 + now.minute;

    // Si estamos antes de la ventana, la próxima es al inicio
    if (currentMinutes < startMinutes) {
      final nextTime = _minutesToTimeOfDay(startMinutes);
      return '${nextTime.hour.toString().padLeft(2, '0')}:${nextTime.minute.toString().padLeft(2, '0')}';
    }

    // Si estamos después de la ventana, la próxima es mañana al inicio
    if (currentMinutes >= endMinutes) {
      final nextTime = _minutesToTimeOfDay(startMinutes);
      return 'Mañana ${nextTime.hour.toString().padLeft(2, '0')}:${nextTime.minute.toString().padLeft(2, '0')}';
    }

    // Estamos dentro de la ventana, calcular próxima basado en repeatMinutes
    if (repeatMinutes > 0) {
      // Calcular cuántos intervalos han pasado desde el inicio
      final minutesSinceStart = currentMinutes - startMinutes;
      final intervalsElapsed = minutesSinceStart ~/ repeatMinutes;
      final nextNotificationMinutes =
          startMinutes + ((intervalsElapsed + 1) * repeatMinutes);

      // Si la próxima está fuera de la ventana, es mañana
      if (nextNotificationMinutes >= endMinutes) {
        final nextTime = _minutesToTimeOfDay(startMinutes);
        return 'Mañana ${nextTime.hour.toString().padLeft(2, '0')}:${nextTime.minute.toString().padLeft(2, '0')}';
      }

      final nextTime = _minutesToTimeOfDay(nextNotificationMinutes);
      return '${nextTime.hour.toString().padLeft(2, '0')}:${nextTime.minute.toString().padLeft(2, '0')}';
    }

    return 'No programado';
  }

  Future<void> _updateWaterReminder({
    required BuildContext context,
    required bool enabled,
    required int cupSize,
    required int startMinutes,
    required int endMinutes,
    required double dailyGoal,
  }) async {
    final reminderBox = Hive.isBoxOpen('reminders')
        ? Hive.box<Reminder>('reminders')
        : await Hive.openBox<Reminder>('reminders');
    final notificationService = NotificationService();

    final glassCount = _calculateGlassCount(dailyGoal, cupSize);
    final windowMinutes = _calculateWindowMinutes(startMinutes, endMinutes);
    final repeatMinutes = _calculateRepeatMinutes(glassCount, windowMinutes);
    final startTime = _minutesToTimeOfDay(startMinutes);

    final updatedReminder = Reminder(
      id: _waterReminderId,
      title: 'Beber agua',
      hour: startTime.hour,
      minute: startTime.minute,
      days: List<bool>.filled(7, true),
      isActive: enabled,
      repeatMinutes: repeatMinutes,
    );

    await reminderBox.put(_waterReminderId, updatedReminder);

    if (enabled) {
      final hasPermissions =
          await notificationService.checkAndRequestPermissions();
      if (!hasPermissions) {
        await reminderBox.put(
          _waterReminderId,
          updatedReminder.copyWith(isActive: false),
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Permisos de notificacion requeridos para recordatorios de agua.'),
          ),
        );
        return;
      }

      // NO programar notificaciones semanales - el servicio foreground las maneja
      // await notificationService.scheduleWeeklyNotification(
      //   _waterReminderId.hashCode,
      //   'Beber agua',
      //   'Hora de hidratarte.',
      //   startTime,
      //   List<bool>.filled(7, true),
      // );

      // Reiniciar el servicio foreground para aplicar cambios
      final isServiceRunning = await ForegroundReminderService.isRunning();
      if (isServiceRunning) {
        await ForegroundReminderService.stop();
        await Future.delayed(const Duration(milliseconds: 500));
      }
      await ForegroundReminderService.start();

      if (context.mounted && enabled) {
        final glassCount = _calculateGlassCount(dailyGoal, cupSize);
        final nextTime = _getNextWaterNotificationTime(
            startMinutes, endMinutes, repeatMinutes);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Recordatorios de agua activados 💧\n'
              '$glassCount vasos cada ${_formatInterval(repeatMinutes)}\n'
              'Próxima notificación: $nextTime',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } else {
      await notificationService.cancelWeeklyNotifications(
        _waterReminderId.hashCode,
        List<bool>.filled(7, true),
      );
    }
  }

  Future<void> _showWaterPlanDialog(
    BuildContext context,
    Box settingsBox,
    WaterIntakeProvider waterProvider,
  ) async {
    final timeFormatService =
        Provider.of<TimeFormatService>(context, listen: false);
    int cupSize = settingsBox.get(_waterCupSizeKey, defaultValue: 250) as int;
    bool remindersEnabled =
        settingsBox.get(_waterReminderEnabledKey, defaultValue: false) as bool;
    int startMinutes =
        settingsBox.get(_waterReminderStartKey, defaultValue: 8 * 60) as int;
    int endMinutes =
        settingsBox.get(_waterReminderEndKey, defaultValue: 22 * 60) as int;

    final cupController = TextEditingController(text: cupSize.toString());

    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final glassCount = _calculateGlassCount(
            waterProvider.dailyGoal,
            cupSize,
          );
          final windowMinutes =
              _calculateWindowMinutes(startMinutes, endMinutes);
          final repeatMinutes =
              _calculateRepeatMinutes(glassCount, windowMinutes);
          final startTime = _minutesToTimeOfDay(startMinutes);
          final endTime = _minutesToTimeOfDay(endMinutes);

          return AlertDialog(
            title: const Text('Plan de hidratacion'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: cupController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Tamano de vaso (ml)',
                    ),
                    onChanged: (value) {
                      final parsed = int.tryParse(value) ?? cupSize;
                      setState(() => cupSize = parsed);
                    },
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Activar recordatorios'),
                    value: remindersEnabled,
                    onChanged: (value) =>
                        setState(() => remindersEnabled = value),
                  ),
                  const SizedBox(height: 4),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hora inicio'),
                    trailing: Text(
                      timeFormatService.formatTimeOfDay(startTime, context),
                    ),
                    onTap: () async {
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: startTime,
                        builder: (context, child) {
                          if (child == null) return const SizedBox();
                          return MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              alwaysUse24HourFormat:
                                  timeFormatService.use24HourFormat,
                            ),
                            child: Localizations.override(
                              context: context,
                              locale: timeFormatService.use24HourFormat
                                  ? const Locale('es', 'ES')
                                  : const Locale('en', 'US'),
                              child: child,
                            ),
                          );
                        },
                      );
                      if (selected != null) {
                        setState(
                            () => startMinutes = _timeOfDayToMinutes(selected));
                      }
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hora fin'),
                    trailing: Text(
                      timeFormatService.formatTimeOfDay(endTime, context),
                    ),
                    onTap: () async {
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: endTime,
                        builder: (context, child) {
                          if (child == null) return const SizedBox();
                          return MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              alwaysUse24HourFormat:
                                  timeFormatService.use24HourFormat,
                            ),
                            child: Localizations.override(
                              context: context,
                              locale: timeFormatService.use24HourFormat
                                  ? const Locale('es', 'ES')
                                  : const Locale('en', 'US'),
                              child: child,
                            ),
                          );
                        },
                      );
                      if (selected != null) {
                        setState(
                            () => endMinutes = _timeOfDayToMinutes(selected));
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Vasos estimados: $glassCount',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Intervalo: ${_formatInterval(repeatMinutes)}',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'ℹ️ Recibirás una notificación cada ${_formatInterval(repeatMinutes)} durante el horario seleccionado.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey[600],
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () async {
                  final parsedCup = int.tryParse(cupController.text);
                  if (parsedCup == null || parsedCup <= 0) {
                    return;
                  }

                  await settingsBox.put(_waterCupSizeKey, parsedCup);
                  await settingsBox.put(
                      _waterReminderEnabledKey, remindersEnabled);
                  await settingsBox.put(_waterReminderStartKey, startMinutes);
                  await settingsBox.put(_waterReminderEndKey, endMinutes);

                  if (context.mounted) {
                    await _updateWaterReminder(
                      context: context,
                      enabled: remindersEnabled,
                      cupSize: parsedCup,
                      startMinutes: startMinutes,
                      endMinutes: endMinutes,
                      dailyGoal: waterProvider.dailyGoal,
                    );
                  }

                  if (context.mounted) {
                    Navigator.pop(context);
                  }
                },
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _editWaterLogDialog(
    BuildContext context,
    WaterLog log,
    WaterIntakeProvider provider,
  ) {
    final TextEditingController controller = TextEditingController(
      text: log.amount.toString(),
    );
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar Registro'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Cantidad (ml)'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              final amount = double.tryParse(controller.text);
              if (amount != null && amount > 0) {
                provider.editWaterLog(log, amount);
                Navigator.pop(context);
              }
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userProvider = Provider.of<UserProvider>(context);
    final waterProvider = Provider.of<WaterIntakeProvider>(context);
    final currentUser = userProvider.user;
    final timeFormatService = Provider.of<TimeFormatService>(context);

    final bool isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final String catImagePath = isDarkMode
        ? 'assets/images/gato_agua_dark.png'
        : 'assets/images/gato_agua_light.png';

    final settingsBox = Hive.box('settings');

    return ValueListenableBuilder(
      valueListenable: settingsBox.listenable(),
      builder: (context, Box settingsBox, _) {
        return ValueListenableBuilder(
          valueListenable: waterProvider.waterLogBox.listenable(),
          builder: (context, Box<WaterLog> box, _) {
            final viewMode = settingsBox.get(
              _waterViewModeKey,
              defaultValue: _waterViewAquarium,
            ) as String;
            if (currentUser == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(
                    'Por favor, crea un perfil de usuario para poder registrar tu ingesta de agua.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final intakeForSelectedDate =
                waterProvider.getWaterIntakeForDate(waterProvider.selectedDate);
            final logsForSelectedDate = waterProvider.getLogsForSelectedDate();
            final cupSize =
                settingsBox.get(_waterCupSizeKey, defaultValue: 250) as int;
            final remindersEnabled = settingsBox.get(_waterReminderEnabledKey,
                defaultValue: false) as bool;
            final startMinutes = settingsBox.get(_waterReminderStartKey,
                defaultValue: 8 * 60) as int;
            final endMinutes = settingsBox.get(_waterReminderEndKey,
                defaultValue: 22 * 60) as int;
            final glassCount =
                _calculateGlassCount(waterProvider.dailyGoal, cupSize);
            final windowMinutes =
                _calculateWindowMinutes(startMinutes, endMinutes);
            final repeatMinutes =
                _calculateRepeatMinutes(glassCount, windowMinutes);
            final startTime = _minutesToTimeOfDay(startMinutes);
            final endTime = _minutesToTimeOfDay(endMinutes);

            return SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (waterProvider.dailyGoal > 0)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => waterProvider.showEditGoalDialog(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Meta Diaria: ${waterProvider.dailyGoal.toInt()} ml',
                                  style: GoogleFonts.lato(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 14,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withOpacity(0.45),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        Text(
                          _viewLabel(viewMode),
                          style: GoogleFonts.lato(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withOpacity(0.7),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Cambiar vista',
                          icon: const Icon(Icons.settings),
                          onPressed: () =>
                              _showViewModeDialog(context, settingsBox),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (viewMode == _waterViewAquarium)
                      SizedBox(
                        height: 250,
                        child: Card(
                          elevation: 4,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: AquariumWidget(
                            totalWater: intakeForSelectedDate,
                            dailyGoal: waterProvider.dailyGoal,
                          ),
                        ),
                      )
                    else
                      _buildSimpleWaterCard(
                        context,
                        intakeForSelectedDate,
                        waterProvider.dailyGoal,
                      ),
                    const SizedBox(height: 12),
                    if (waterProvider.dailyGoal > 0)
                      Column(
                        children: [
                          const SizedBox(height: 8),
                          Card(
                            elevation: 2,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.local_drink, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Plan de hidratacion',
                                          style: GoogleFonts.lato(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () => _showWaterPlanDialog(
                                          context,
                                          settingsBox,
                                          waterProvider,
                                        ),
                                        child: const Text('Configurar'),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Vasos: $glassCount x ${cupSize.toInt()} ml',
                                    style: GoogleFonts.lato(fontSize: 12),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    remindersEnabled
                                        ? 'Recordatorios cada ${_formatInterval(repeatMinutes)} de ${timeFormatService.formatTimeOfDay(startTime, context)} a ${timeFormatService.formatTimeOfDay(endTime, context)}'
                                        : 'Recordatorios desactivados',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withOpacity(0.7),
                                    ),
                                  ),
                                  if (remindersEnabled && repeatMinutes > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.schedule,
                                            size: 14,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Próximo: ${_getNextWaterNotificationTime(startMinutes, endMinutes, repeatMinutes)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (remindersEnabled)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4.0),
                                      child: Text(
                                        'Para intervalos exactos, activa el servicio de recordatorios.',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withOpacity(0.6),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Card(
                        elevation: 2,
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            children: [
                              Text(
                                'Establece tu meta de agua',
                                style: GoogleFonts.lato(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Define una meta diaria para mantenerte hidratado.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              ElevatedButton.icon(
                                onPressed: () =>
                                    waterProvider.showEditGoalDialog(context),
                                icon: const Icon(Icons.add_circle_outline),
                                label: const Text('Establecer Meta'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _buildWaterButton(
                            cupSize.toDouble(),
                            waterProvider,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildWaterButton(500, waterProvider),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildAddCustomButton(context, waterProvider),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios),
                          onPressed: waterProvider.goToPreviousDay,
                        ),
                        Expanded(
                          child: Text(
                            DateFormat.yMMMMd(
                              'es',
                            ).format(waterProvider.selectedDate),
                            textAlign: TextAlign.center,
                            style: GoogleFonts.lato(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_forward_ios),
                          onPressed: waterProvider.goToNextDay,
                        ),
                      ],
                    ),
                    const Divider(),
                    Stack(
                      children: [
                        if (logsForSelectedDate.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 60.0),
                            child: EmptyStateWidget(
                              icon: Icons.water_drop,
                              title: 'Aún no has añadido agua hoy',
                              subtitle: 'Comienza a registrar tu hidratación',
                              iconColor: Colors.blue[400],
                              padding: const EdgeInsets.all(24),
                            ),
                          )
                        else
                          ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: logsForSelectedDate.length,
                            itemBuilder: (context, index) {
                              final log = logsForSelectedDate[index];
                              return ListTile(
                                leading: const Icon(
                                  Icons.local_drink,
                                  color: Colors.blue,
                                ),
                                title: Text(
                                  '${log.amount.toInt()} ml',
                                  style: GoogleFonts.lato(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  Provider.of<TimeFormatService>(context)
                                      .formatTime(log.timestamp),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit,
                                        color: Colors.grey,
                                      ),
                                      onPressed: () => _editWaterLogDialog(
                                        context,
                                        log,
                                        waterProvider,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete,
                                        color: Colors.redAccent,
                                      ),
                                      onPressed: () =>
                                          waterProvider.deleteWaterLog(log),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: Image.asset(
                            catImagePath,
                            width: 100,
                            height: 100,
                            errorBuilder: (c, o, s) => const SizedBox(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSimpleWaterCard(
    BuildContext context,
    double intake,
    double goal,
  ) {
    final theme = Theme.of(context);
    final progress = goal <= 0 ? 0.0 : (intake / goal).clamp(0.0, 1.0);
    final remaining = (goal - intake).clamp(0.0, double.infinity);

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.local_drink,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Progreso de hoy',
                    style: GoogleFonts.lato(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  '${(progress * 100).toInt()}%',
                  style: GoogleFonts.lato(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildWaterStatChip(
                  context,
                  label: 'Actual',
                  value: '${intake.toInt()} ml',
                  fillProgress: progress,
                ),
                const SizedBox(width: 8),
                _buildWaterStatChip(
                  context,
                  label: 'Meta',
                  value: '${goal.toInt()} ml',
                  fillProgress: 1.0,
                ),
                const SizedBox(width: 8),
                _buildWaterStatChip(
                  context,
                  label: remaining == 0 ? 'Logrado' : 'Faltan',
                  value: remaining == 0 ? '✓' : '${remaining.toInt()} ml',
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 12,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              remaining == 0
                  ? 'Meta alcanzada'
                  : 'Faltan ${remaining.toInt()} ml para la meta',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurface.withOpacity(0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaterStatChip(
    BuildContext context, {
    required String label,
    required String value,
    double? fillProgress,
  }) {
    final theme = Theme.of(context);
    final fill = (fillProgress ?? 0).clamp(0.0, 1.0);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: fillProgress == null
              ? theme.colorScheme.surfaceContainerHighest
              : theme.colorScheme.primary
                  .withValues(alpha: 0.15 + (0.45 * fill)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurface.withOpacity(0.6),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: GoogleFonts.lato(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaterButton(double amount, WaterIntakeProvider provider) {
    return OutlinedButton.icon(
      onPressed: () => provider.addWaterLog(amount),
      icon: const Icon(Icons.local_drink_outlined, size: 16),
      label: Text('${amount.toInt()} ml', style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildAddCustomButton(
    BuildContext context,
    WaterIntakeProvider provider,
  ) {
    return OutlinedButton.icon(
      onPressed: () => _showAddWaterDialog(context, provider),
      icon: const Icon(Icons.add, size: 16),
      label: const Text('Otro', style: TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
