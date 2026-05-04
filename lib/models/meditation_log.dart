import 'dart:convert';

class MeditationLog {
  final String id;
  final DateTime startTime;
  final DateTime endTime;
  final int durationInSeconds;
  final String meditationType;
  final int? targetDurationSeconds;
  final String breathingLevel;
  final String breathingPattern;
  final int pausedSeconds;

  MeditationLog({
    required this.id,
    required this.startTime,
    required this.endTime,
    required this.durationInSeconds,
    this.meditationType = 'Libre',
    this.targetDurationSeconds,
    this.breathingLevel = 'Principiante',
    this.breathingPattern = 'Flujo suave',
    this.pausedSeconds = 0,
  });

  // Convierte el objeto MeditationLog a un mapa para JSON
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'startTime': startTime.toIso8601String(),
      'endTime': endTime.toIso8601String(), // Corregido el error de tipeo
      'durationInSeconds': durationInSeconds,
      'meditationType': meditationType,
      'targetDurationSeconds': targetDurationSeconds,
      'breathingLevel': breathingLevel,
      'breathingPattern': breathingPattern,
      'pausedSeconds': pausedSeconds,
    };
  }

  // Crea un objeto MeditationLog desde un mapa
  factory MeditationLog.fromMap(Map<String, dynamic> map) {
    return MeditationLog(
      id: map['id'],
      startTime: DateTime.parse(map['startTime']),
      endTime: DateTime.parse(map['endTime']),
      durationInSeconds: map['durationInSeconds'],
      meditationType: map['meditationType'] as String? ?? 'Libre',
      targetDurationSeconds: map['targetDurationSeconds'] as int?,
      breathingLevel: map['breathingLevel'] as String? ?? 'Principiante',
      breathingPattern: map['breathingPattern'] as String? ?? 'Flujo suave',
      pausedSeconds: map['pausedSeconds'] as int? ?? 0,
    );
  }

  // Codifica a JSON String
  String toJson() => json.encode(toMap());

  // Decodifica desde JSON String
  factory MeditationLog.fromJson(String source) =>
      MeditationLog.fromMap(json.decode(source));
}
