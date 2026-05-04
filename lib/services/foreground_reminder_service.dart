import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/daily_task.dart';
import '../models/reminder.dart';
import 'notification_service.dart';

/// Servicio Foreground que verifica recordatorios cada minuto
/// Garantiza notificaciones exactas a la hora programada
class ForegroundReminderService {
  static const String notificationChannelId = 'foreground_reminder_service';
  static const String notificationChannelName = 'Servicio de Recordatorios';
  static const int notificationId = 1000;

  /// Inicializar y comenzar el servicio foreground
  static Future<void> start() async {
    // Inicializar foreground task
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: notificationChannelId,
        channelName: notificationChannelName,
        channelDescription: 'Mantiene activo el servicio de recordatorios',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction:
            ForegroundTaskEventAction.repeat(5000), // Verificar cada 5 segundos
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );

    // Iniciar el servicio
    await FlutterForegroundTask.startService(
      notificationTitle: 'Recordatorios activos',
      notificationText: 'Verificando recordatorios programados',
      callback: startCallback,
    );

    developer.log(
      '✅ ForegroundReminderService started',
      name: 'ForegroundReminderService',
    );
  }

  /// Detener el servicio foreground
  static Future<void> stop() async {
    await FlutterForegroundTask.stopService();
    developer.log(
      '⏹️ ForegroundReminderService stopped',
      name: 'ForegroundReminderService',
    );
  }

  /// Verificar si el servicio está corriendo
  static Future<bool> isRunning() async {
    return await FlutterForegroundTask.isRunningService;
  }
}

/// Callback que se ejecuta en el servicio foreground
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(ReminderTaskHandler());
}

/// Handler que verifica los recordatorios
class ReminderTaskHandler extends TaskHandler {
  int _lastCheckedMinute = -1;
  final Map<String, DateTime> _triggeredToday =
      {}; // Cambiado a Map para guardar última hora disparada
  final Map<String, DateTime> _taskTriggeredToday = {};
  static const String _waterReminderId = 'water_reminder';
  static const String _waterReminderStartKey = 'water_reminder_start_min';
  static const String _waterReminderEndKey = 'water_reminder_end_min';
  static const String _waterLastTriggerKey = 'water_last_trigger_timestamp';
  static const String _waterLastTriggerDateKey = 'water_last_trigger_date';
  static const int _taskNoTimeStartMinutes = 8 * 60;
  static const int _taskNoTimeEndMinutes = 22 * 60;
  static const int _taskNoTimeIntervalMinutes = 4 * 60;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    developer.log(
      '🚀 ReminderTaskHandler started at $timestamp',
      name: 'ForegroundReminderService',
    );
  }

  @override
  void onRepeatEvent(DateTime timestamp) async {
    try {
      final now = DateTime.now();
      final currentMinute = now.hour * 60 + now.minute;

      // Solo verificar cuando cambia el minuto
      if (currentMinute == _lastCheckedMinute) {
        return;
      }

      _lastCheckedMinute = currentMinute;

      // Limpiar recordatorios disparados del día anterior
      if (now.hour == 0 && now.minute == 0) {
        _triggeredToday.clear();
        _taskTriggeredToday.clear();

        // Limpiar también el estado persistente de agua del día anterior
        try {
          final settingsBox = Hive.isBoxOpen('settings')
              ? Hive.box('settings')
              : await Hive.openBox('settings');
          await settingsBox.delete(_waterLastTriggerKey);
          await settingsBox.delete(_waterLastTriggerDateKey);
          developer.log(
            '🧹 Cleared water reminder state for new day',
            name: 'ForegroundReminderService',
          );
        } catch (e) {
          developer.log(
            '⚠️ Failed to clear water state: $e',
            name: 'ForegroundReminderService',
          );
        }
      }

      developer.log(
        '⏰ Checking reminders at ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
        name: 'ForegroundReminderService',
      );

      // Inicializar Hive si es necesario
      if (!Hive.isBoxOpen('reminders')) {
        await Hive.initFlutter();
        // Registrar adaptador de Reminder si no está registrado
        if (!Hive.isAdapterRegistered(12)) {
          Hive.registerAdapter(ReminderAdapter());
        }
      }

      // Abrir box de recordatorios
      Box<Reminder> remindersBox;
      if (Hive.isBoxOpen('reminders')) {
        remindersBox = Hive.box<Reminder>('reminders');
      } else {
        remindersBox = await Hive.openBox<Reminder>('reminders');
      }

      // Abrir box de configuraciones
      Box settingsBox;
      if (Hive.isBoxOpen('settings')) {
        settingsBox = Hive.box('settings');
      } else {
        settingsBox = await Hive.openBox('settings');
      }

      int waterStartMinutes = 8 * 60;
      int waterEndMinutes = 22 * 60;
      try {
        waterStartMinutes = settingsBox.get(_waterReminderStartKey,
            defaultValue: waterStartMinutes) as int;
        waterEndMinutes = settingsBox.get(_waterReminderEndKey,
            defaultValue: waterEndMinutes) as int;
      } catch (_) {}

      int checkedCount = 0;
      int triggeredCount = 0;

      // Verificar cada recordatorio activo
      for (var reminder in remindersBox.values) {
        if (!reminder.isActive) continue;

        checkedCount++;

        // Verificar si este recordatorio debe dispararse hoy
        final currentWeekday = now.weekday; // 1=Lun, 7=Dom
        final dayIndex = currentWeekday - 1; // 0=Lun, 6=Dom

        if (dayIndex < 0 ||
            dayIndex >= reminder.days.length ||
            !reminder.days[dayIndex]) {
          continue;
        }

        // Verificar si es la hora exacta O si debe repetirse
        bool shouldTrigger = false;
        final reminderKey =
            '${reminder.id}_${now.year}_${now.month}_${now.day}';

        if (reminder.id == _waterReminderId && reminder.repeatMinutes > 0) {
          final withinWindow = _isWithinWaterWindow(
            waterStartMinutes,
            waterEndMinutes,
            currentMinute,
          );

          developer.log(
            '💧 Water reminder check: withinWindow=$withinWindow (${_formatMinutes(waterStartMinutes)}-${_formatMinutes(waterEndMinutes)}, current=${_formatMinutes(currentMinute)}, repeat=${reminder.repeatMinutes}min)',
            name: 'ForegroundReminderService',
          );

          if (withinWindow) {
            // Recuperar último trigger del día desde Hive
            final lastTriggeredStoredTimestamp =
                settingsBox.get(_waterLastTriggerKey) as int?;
            final lastTriggeredStoredDate =
                settingsBox.get(_waterLastTriggerDateKey) as String?;
            final todayString = '${now.year}-${now.month}-${now.day}';

            DateTime? lastTriggered = _triggeredToday[reminderKey];

            // Si no está en memoria pero está en Hive del mismo día, restaurarlo
            if (lastTriggered == null &&
                lastTriggeredStoredTimestamp != null &&
                lastTriggeredStoredDate == todayString) {
              lastTriggered = DateTime.fromMillisecondsSinceEpoch(
                  lastTriggeredStoredTimestamp);
              _triggeredToday[reminderKey] = lastTriggered;
              developer.log(
                '📥 Restored water reminder last trigger from storage: $lastTriggered',
                name: 'ForegroundReminderService',
              );
            }

            if (lastTriggered == null) {
              // Primera notificación del día - disparar inmediatamente
              shouldTrigger = true;
              developer.log(
                '🔔 Water: First notification of the day',
                name: 'ForegroundReminderService',
              );
            } else {
              final minutesSinceLastTrigger =
                  now.difference(lastTriggered).inMinutes;

              // IMPORTANTE: Verificar que haya pasado al menos 1 minuto completo
              // para evitar múltiples disparos dentro del mismo minuto
              final secondsSinceLastTrigger =
                  now.difference(lastTriggered).inSeconds;

              developer.log(
                '⏱️ Water: Time since last trigger: ${minutesSinceLastTrigger}min ${secondsSinceLastTrigger}s / ${reminder.repeatMinutes}min required',
                name: 'ForegroundReminderService',
              );

              // Solo disparar si han pasado los minutos completos Y al menos 60 segundos
              if (minutesSinceLastTrigger >= reminder.repeatMinutes &&
                  secondsSinceLastTrigger >= 60) {
                shouldTrigger = true;
                developer.log(
                  '🔔 Water: Repeat interval reached',
                  name: 'ForegroundReminderService',
                );
              }
            }
          } else {
            developer.log(
              '⏸️ Water reminder outside window',
              name: 'ForegroundReminderService',
            );
          }
        } else if (reminder.hour == now.hour && reminder.minute == now.minute) {
          // Es la hora exacta para recordatorios no repetitivos
          shouldTrigger = true;
        } else if (reminder.repeatMinutes > 0 &&
            reminder.id != _waterReminderId) {
          // Para otros recordatorios repetitivos (no agua)
          final lastTriggered = _triggeredToday[reminderKey];
          if (lastTriggered != null) {
            final minutesSinceLastTrigger =
                now.difference(lastTriggered).inMinutes;
            if (minutesSinceLastTrigger >= reminder.repeatMinutes) {
              shouldTrigger = true;
            }
          } else if (reminder.hour == now.hour &&
              reminder.minute == now.minute) {
            shouldTrigger = true;
          }
        }

        if (shouldTrigger) {
          // Protección adicional: para recordatorios de agua, verificar una vez más
          // contra el timestamp en Hive antes de disparar
          if (reminder.id == _waterReminderId) {
            final lastTriggeredStoredTimestamp =
                settingsBox.get(_waterLastTriggerKey) as int?;
            if (lastTriggeredStoredTimestamp != null) {
              final lastTriggeredStored = DateTime.fromMillisecondsSinceEpoch(
                  lastTriggeredStoredTimestamp);
              final secondsSinceStored =
                  now.difference(lastTriggeredStored).inSeconds;

              // Si ya se disparó hace menos de 60 segundos, cancelar
              if (secondsSinceStored < 60) {
                developer.log(
                  '⚠️ Water: Cancelled duplicate notification (only ${secondsSinceStored}s since last)',
                  name: 'ForegroundReminderService',
                );
                continue;
              }
            }
          }

          _triggeredToday[reminderKey] = now;

          // Persistir timestamp para recordatorios de agua
          if (reminder.id == _waterReminderId) {
            try {
              final todayString = '${now.year}-${now.month}-${now.day}';
              await settingsBox.put(
                  _waterLastTriggerKey, now.millisecondsSinceEpoch);
              await settingsBox.put(_waterLastTriggerDateKey, todayString);
              developer.log(
                '💾 Saved water reminder trigger time to storage: $now',
                name: 'ForegroundReminderService',
              );
            } catch (e) {
              developer.log(
                '⚠️ Failed to save water reminder trigger time: $e',
                name: 'ForegroundReminderService',
              );
            }
          }

          developer.log(
            '🔔 Triggering reminder: ${reminder.title} at ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
            name: 'ForegroundReminderService',
          );

          // Disparar notificación
          final notificationService = NotificationService();
          await notificationService.init();

          // Mensaje personalizado para agua
          final notificationBody = reminder.id == _waterReminderId
              ? '💧 Es hora de hidratarte. ¡Bebe un vaso de agua!'
              : 'Es hora de tu hábito diario';

          await notificationService.showNotification(
            reminder.id.hashCode + now.hour * 60 + now.minute,
            reminder.title,
            notificationBody,
          );

          triggeredCount++;
        }
      }

      // Actualizar notificación foreground
      if (checkedCount > 0) {
        FlutterForegroundTask.updateService(
          notificationTitle: 'Recordatorios activos',
          notificationText: '$checkedCount recordatorios programados',
        );
      }

      if (triggeredCount > 0) {
        developer.log(
          '✅ Triggered $triggeredCount reminders',
          name: 'ForegroundReminderService',
        );
      }

      // === TAREAS DIARIAS ===
      Box tasksBox;
      if (Hive.isBoxOpen('daily_tasks')) {
        tasksBox = Hive.box('daily_tasks');
      } else {
        tasksBox = await Hive.openBox('daily_tasks');
      }

      int taskCheckedCount = 0;
      int taskTriggeredCount = 0;

      for (int i = 0; i < tasksBox.length; i++) {
        final raw = tasksBox.getAt(i);
        if (raw is! Map) continue;

        final task = DailyTask.fromMap(raw);

        if (!task.shouldShowOnDay(now)) {
          continue;
        }

        final isCompleted = task.repeatType == TaskRepeatType.weekly
            ? task.isCompletedOnDay(now)
            : task.completed;

        if (isCompleted) {
          continue;
        }

        taskCheckedCount++;

        final taskKeyBase = '${task.id}_${now.year}_${now.month}_${now.day}';
        bool shouldTriggerTask = false;

        if (_isWithinNoTimeWindow(currentMinute)) {
          shouldTriggerTask = true;
        }

        if (shouldTriggerTask) {
          final triggerKey = '${taskKeyBase}_no_time';
          final lastTriggered = _taskTriggeredToday[triggerKey];
          if (lastTriggered != null) {
            final minutesSinceLast = now.difference(lastTriggered).inMinutes;
            if (minutesSinceLast < _taskNoTimeIntervalMinutes) {
              continue;
            }
          }
          _taskTriggeredToday[triggerKey] = now;

          developer.log(
            '🔔 Triggering task: ${task.title} at ${now.hour}:${now.minute}',
            name: 'ForegroundReminderService',
          );

          final notificationService = NotificationService();
          await notificationService.init();

          await notificationService.showNotification(
            task.id.hashCode + 500000 + currentMinute,
            task.title,
            'Tarea diaria pendiente',
          );

          taskTriggeredCount++;
        }
      }

      if (taskTriggeredCount > 0) {
        developer.log(
          '✅ Triggered $taskTriggeredCount task notifications',
          name: 'ForegroundReminderService',
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        '❌ Error in ReminderTaskHandler: $e\n$stackTrace',
        name: 'ForegroundReminderService',
      );
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool? quick) async {
    developer.log(
      '⏹️ ReminderTaskHandler destroyed at $timestamp',
      name: 'ForegroundReminderService',
    );
  }

  bool _isWithinWaterWindow(
      int startMinutes, int endMinutes, int currentMinutes) {
    if (endMinutes > startMinutes) {
      return currentMinutes >= startMinutes && currentMinutes <= endMinutes;
    }
    return currentMinutes >= startMinutes || currentMinutes <= endMinutes;
  }

  bool _isWithinNoTimeWindow(int currentMinutes) {
    if (_taskNoTimeEndMinutes > _taskNoTimeStartMinutes) {
      return currentMinutes >= _taskNoTimeStartMinutes &&
          currentMinutes <= _taskNoTimeEndMinutes;
    }
    return currentMinutes >= _taskNoTimeStartMinutes ||
        currentMinutes <= _taskNoTimeEndMinutes;
  }

  String _formatMinutes(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}
