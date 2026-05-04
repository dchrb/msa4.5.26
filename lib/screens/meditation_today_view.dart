import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:myapp/providers/meditation_provider.dart';
import 'package:myapp/services/time_format_service.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'dart:async';

// ignore_for_file: unused_field, expected_token, missing_identifier, unexpected_token, expected_class_member, undefined_identifier, expected_executable

enum _BreathPhase { inhale, hold, exhale, hold2 }

class _BreathPatternConfig {
  final String label;
  final int inhaleSeconds;
  final int holdSeconds;
  final int exhaleSeconds;
  final int holdAfterExhaleSeconds;

  const _BreathPatternConfig({
    required this.label,
    required this.inhaleSeconds,
    required this.holdSeconds,
    required this.exhaleSeconds,
    required this.holdAfterExhaleSeconds,
  });

  int get totalSeconds =>
      inhaleSeconds + holdSeconds + exhaleSeconds + holdAfterExhaleSeconds;
}

class MeditationTodayView extends StatefulWidget {
  const MeditationTodayView({super.key});

  @override
  State<MeditationTodayView> createState() => _MeditationTodayViewState();
}

class _MeditationTodayViewState extends State<MeditationTodayView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _timer;
  int _secondsElapsed = 0;
  int? _selectedDuration;
  bool _isMeditating = false;
  bool _isPaused = false;
  DateTime? _startTime;
  String _meditationType = 'Libre';
  String _breathingLevel = 'Principiante';
  int _breathingSeconds = 4;
  String _breathingPattern = 'Flujo suave';
  Duration _totalPausedDuration = Duration.zero;
  DateTime? _pauseStartedAt;
  static const int _minSessionSeconds = 60;

  late AnimationController _breatheController;
  late Animation<double> _breatheAnimation;
  bool _showBreathingGuide = false;

  final List<int> _durations = [300, 600, 900, 1200, 1800];
  late final List<String> _meditationTypes = [
    'Libre',
    'Mindfulness',
    'Respiración',
    'Body Scan',
    'Gratitud',
    'Visualización',
    'Mantra',
    'Sueño rapido',
  ];

  late final Map<String, String> _meditationDescriptions = {
    'Libre':
        'Meditación sin estructura específica. Simplemente siéntate en silencio y observa tu experiencia presente.',
    'Mindfulness':
        'Atención plena al momento presente. Observa tus pensamientos y sensaciones sin juzgar.',
    'Respiración':
        'Enfoca toda tu atención en la respiración. Nota cada inhalación y exhalación.',
    'Body Scan':
        'Escaneo corporal. Lleva tu atención a cada parte del cuerpo, desde los pies hasta la cabeza.',
    'Gratitud':
        'Reflexiona sobre las cosas por las que estás agradecido. Cultiva sentimientos de aprecio.',
    'Visualización':
        'Usa tu imaginación para visualizar escenas, lugares o situaciones que te traigan paz.',
    'Mantra':
        'Repite una palabra o frase poderosa para calmar la mente y aumentar tu enfoque.',
    'Sueño rapido':
        'Respiración guiada para relajarte y facilitar el sueño. Ajusta el patrón a tu preferencia.',
  };

  final Map<String, IconData> _meditationIcons = {
    'Libre': Icons.self_improvement,
    'Mindfulness': Icons.psychology,
    'Respiración': Icons.air,
    'Body Scan': Icons.accessibility_new,
    'Gratitud': Icons.favorite,
    'Visualización': Icons.remove_red_eye,
    'Mantra': Icons.speaker,
    'Sueño rapido': Icons.nightlight_round,
  };

  final List<String> _breathingPatterns = [
    'Flujo suave',
    'Cuadrada 4-4-4-4',
    '4-7-8 (sueño)',
  ];

  final Map<String, String> _breathingPatternDescriptions = {
    'Flujo suave':
        'Inhala y exhala sin pausas. La velocidad depende del nivel seleccionado.',
    'Cuadrada 4-4-4-4':
        'Respiración en 4 tiempos iguales: Inhala 4 → Mantén 4 → Exhala 4 → Mantén 4. Duración según el nivel que elijas.',
    '4-7-8 (sueño)':
        'Inhala 4s, mantén 7s, exhala 8s. Tiempos FIJOS - ideal para conciliar el sueño.',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _breatheController = AnimationController(
      duration: Duration(seconds: _getBreathPatternConfig().totalSeconds),
      vsync: this,
    );
    _breatheAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _breatheController, curve: Curves.easeInOut),
    );
    _loadMeditationPreferences();
  }

  Future<void> _loadMeditationPreferences() async {
    final settingsBox = Hive.isBoxOpen('settings')
        ? Hive.box('settings')
        : await Hive.openBox('settings');

    setState(() {
      _showBreathingGuide = settingsBox.get('meditation_show_breathing_guide',
          defaultValue: false) as bool;
      _selectedDuration = null;
      _meditationType = 'Libre';
      _breathingLevel = 'Principiante';
      _breathingPattern = 'Flujo suave';
      _breathingSeconds = _getBaseSecondsForLevel(_breathingLevel);
    });
    _updateBreathControllerDuration();
  }

  void _setBreathingLevel(String level) {
    setState(() {
      _breathingLevel = level;
      _breathingSeconds = _getBaseSecondsForLevel(level);
    });
    _updateBreathControllerDuration();
    if (_isMeditating && _showBreathingGuide) {
      _breatheController
        ..reset()
        ..repeat();
    }
  }

  int _getBaseSecondsForLevel(String level) {
    switch (level) {
      case 'Intermedio':
        return 6;
      case 'Avanzado':
        return 8;
      case 'Principiante':
      default:
        return 4;
    }
  }

  String _normalizeBreathingPattern(String value) {
    switch (value) {
      case 'Sin retencion':
        return 'Flujo suave';
      case 'Caja':
        return 'Cuadrada 4-4-4-4';
      case '4-7-8':
        return '4-7-8 (sueño)';
      default:
        return value;
    }
  }

  _BreathPatternConfig _getBreathPatternConfig() {
    final base = _breathingSeconds;
    switch (_breathingPattern) {
      case 'Caja':
      case 'Cuadrada 4-4-4-4':
        return _BreathPatternConfig(
          label: 'Cuadrada 4-4-4-4',
          inhaleSeconds: base,
          holdSeconds: base,
          exhaleSeconds: base,
          holdAfterExhaleSeconds: base,
        );
      case '4-7-8':
      case '4-7-8 (sueño)':
        return const _BreathPatternConfig(
          label: '4-7-8 (sueño)',
          inhaleSeconds: 4,
          holdSeconds: 7,
          exhaleSeconds: 8,
          holdAfterExhaleSeconds: 0,
        );
      case 'Sin retencion':
      case 'Flujo suave':
      default:
        return _BreathPatternConfig(
          label: 'Flujo suave',
          inhaleSeconds: base,
          holdSeconds: 0,
          exhaleSeconds: base + 2,
          holdAfterExhaleSeconds: 0,
        );
    }
  }

  void _setBreathingPattern(String pattern) {
    setState(() {
      _breathingPattern = pattern;
    });
    _updateBreathControllerDuration();
    if (_isMeditating && _showBreathingGuide) {
      _breatheController
        ..reset()
        ..repeat();
    }
  }

  void _updateBreathControllerDuration() {
    final config = _getBreathPatternConfig();
    final total = config.totalSeconds.clamp(1, 60);
    _breatheController.duration = Duration(seconds: total);
  }

  void _syncElapsedWithClock() {
    if (_startTime == null) return;
    final now = DateTime.now();
    final elapsed =
        now.difference(_startTime!).inSeconds - _totalPausedDuration.inSeconds;
    _secondsElapsed = elapsed < 0 ? 0 : elapsed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isMeditating) return;
    if (state == AppLifecycleState.resumed) {
      if (!_isPaused) {
        setState(_syncElapsedWithClock);
        if (_showBreathingGuide) {
          _breatheController
            ..reset()
            ..repeat();
        }
      }
    }
  }

  void _toggleMeditation(BuildContext context) {
    if (_isMeditating) {
      _stopMeditation(context);
    } else {
      _startMeditation();
    }
  }

  void _startMeditation() {
    setState(() {
      _isMeditating = true;
      _isPaused = false;
      _secondsElapsed = 0;
      _startTime = DateTime.now();
      _totalPausedDuration = Duration.zero;
      _pauseStartedAt = null;
    });

    if (_showBreathingGuide) {
      _breatheController
        ..reset()
        ..repeat();
    }

    // Siempre activar fullscreen en modo immersivo
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isPaused) {
        setState(_syncElapsedWithClock);
        if (_selectedDuration != null &&
            _secondsElapsed >= _selectedDuration!) {
          _stopMeditation(context);
        }
      }
    });
  }

  void _stopMeditation(BuildContext context) {
    _timer?.cancel();
    _breatheController.stop();
    if (_pauseStartedAt != null) {
      _totalPausedDuration += DateTime.now().difference(_pauseStartedAt!);
      _pauseStartedAt = null;
    }

    // Siempre salir del modo immersive
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    if (_secondsElapsed >= _minSessionSeconds) {
      HapticFeedback.mediumImpact();

      final provider = Provider.of<MeditationProvider>(context, listen: false);
      final endTime = DateTime.now();
      final startTime = endTime.subtract(Duration(seconds: _secondsElapsed));

      provider.addMeditationLog(
        startTime,
        endTime,
        meditationType: _meditationType,
        breathingLevel: _breathingLevel,
        breathingPattern: _breathingPattern,
        targetDurationSeconds: _selectedDuration,
        pausedSeconds: _totalPausedDuration.inSeconds,
      );

      if (mounted) {
        _showSessionSummary(context, _secondsElapsed);
      }
    } else if (_secondsElapsed > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sesión muy corta. Mínimo ${_minSessionSeconds ~/ 60} min para registrarla.',
          ),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 2),
        ),
      );
    }

    setState(() {
      _isMeditating = false;
      _isPaused = false;
      _secondsElapsed = 0;
      _startTime = null;
    });
  }

  void _togglePause() {
    setState(() {
      _isPaused = !_isPaused;
      if (_isPaused) {
        _pauseStartedAt = DateTime.now();
        _breatheController.stop();
      } else {
        if (_pauseStartedAt != null) {
          _totalPausedDuration += DateTime.now().difference(_pauseStartedAt!);
          _pauseStartedAt = null;
        }
        if (_showBreathingGuide) {
          _breatheController
            ..reset()
            ..repeat();
        }
        _syncElapsedWithClock();
      }
    });
    HapticFeedback.lightImpact();
  }

  String _formatDuration(int seconds) {
    final minutes = (seconds / 60).floor().toString().padLeft(2, '0');
    final remainingSeconds = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remainingSeconds';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _breatheController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _showSessionSummary(BuildContext context, int sessionDuration) {
    final targetText = _selectedDuration == null
        ? 'Libre'
        : _formatDuration(_selectedDuration!);
    final pausedText = _totalPausedDuration.inSeconds > 0
        ? _formatDuration(_totalPausedDuration.inSeconds)
        : '0:00';

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Sesion completada'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Duracion: ${_formatDuration(sessionDuration)}'),
              const SizedBox(height: 6),
              Text('Tipo: $_meditationType'),
              const SizedBox(height: 6),
              Text('Objetivo: $targetText'),
              const SizedBox(height: 6),
              Text('Patron: $_breathingPattern'),
              const SizedBox(height: 6),
              Text('Pausas: $pausedText'),
              const SizedBox(height: 12),
              const Text('XP: +10'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDurationChip(BuildContext context, int? seconds, String label) {
    final theme = Theme.of(context);
    final isSelected = _selectedDuration == seconds;

    return InkWell(
      onTap: () {
        setState(() {
          _selectedDuration = seconds;
        });
        HapticFeedback.lightImpact();
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  colors: [
                    theme.colorScheme.primary,
                    theme.colorScheme.primary.withOpacity(0.8),
                  ],
                )
              : null,
          color: isSelected ? null : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outline.withOpacity(0.2),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: theme.colorScheme.primary.withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              fontSize: 14,
              color: isSelected
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Siempre mostrar fullscreen cuando se medita
    if (_isMeditating) {
      return _buildFullscreenMode(context);
    }

    return Scaffold(
      appBar: _isMeditating
          ? AppBar(
              title: const SizedBox.shrink(),
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              elevation: 0,
            )
          : null,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: _isMeditating
                ? [
                    const Color(0xFF2d3561),
                    const Color(0xFF3d4a7f),
                  ]
                : isDark
                    ? [
                        theme.colorScheme.surface,
                        theme.colorScheme.surfaceContainerHighest
                            .withOpacity(0.6),
                      ]
                    : [
                        theme.colorScheme.surface,
                        theme.colorScheme.surface,
                      ],
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            children: [
              // Selector de tipo de meditación
              if (!_isMeditating)
                Container(
                  margin: const EdgeInsets.symmetric(
                      horizontal: 12.0, vertical: 6.0),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: theme.colorScheme.primary.withOpacity(0.15),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withOpacity(0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.spa,
                              color: theme.colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Tipo de meditación',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer,
                                shape: BoxShape.circle,
                              ),
                              child: IconButton(
                                padding: EdgeInsets.all(4),
                                constraints: BoxConstraints(),
                                icon: Icon(
                                  Icons.help_outline,
                                  size: 16,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                                onPressed: () =>
                                    _showMeditationTypesInfo(context),
                                tooltip:
                                    'Ver información sobre tipos de meditación',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 2,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 3.0,
                          children: _meditationTypes.map((type) {
                            final isSelected = _meditationType == type;
                            return InkWell(
                              onTap: () {
                                setState(() {
                                  _meditationType = type;
                                  if (type == 'Sueño rapido') {
                                    _breathingPattern = '4-7-8 (sueño)';
                                  }
                                });
                                _updateBreathControllerDuration();
                                HapticFeedback.lightImpact();
                              },
                              borderRadius: BorderRadius.circular(16),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                decoration: BoxDecoration(
                                  gradient: isSelected
                                      ? LinearGradient(
                                          colors: [
                                            theme.colorScheme.primary,
                                            theme.colorScheme.primary
                                                .withOpacity(0.8),
                                          ],
                                        )
                                      : null,
                                  color: isSelected
                                      ? null
                                      : theme
                                          .colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSelected
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.outline
                                            .withOpacity(0.2),
                                    width: isSelected ? 2 : 1,
                                  ),
                                  boxShadow: isSelected
                                      ? [
                                          BoxShadow(
                                            color: theme.colorScheme.primary
                                                .withOpacity(0.3),
                                            blurRadius: 8,
                                            offset: const Offset(0, 4),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      _meditationIcons[type],
                                      size: 15,
                                      color: isSelected
                                          ? theme.colorScheme.onPrimary
                                          : theme.colorScheme.onSurface,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        type,
                                        style: TextStyle(
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          fontSize: 12,
                                          color: isSelected
                                              ? theme.colorScheme.onPrimary
                                              : theme.colorScheme.onSurface,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        if (_meditationType.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(top: 10.0),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer
                                  .withOpacity(0.3),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color:
                                    theme.colorScheme.primary.withOpacity(0.2),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.lightbulb_outline,
                                  size: 16,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _meditationDescriptions[_meditationType] ??
                                        '',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurface
                                          .withOpacity(0.8),
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

              // Selector de duración
              if (!_isMeditating)
                Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12.0, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: theme.colorScheme.primary.withOpacity(0.15),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withOpacity(0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.timer,
                              color: theme.colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Duración',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 2.2,
                          children: [
                            _buildDurationChip(context, null, 'Libre'),
                            ..._durations.map((seconds) {
                              final minutes = seconds ~/ 60;
                              return _buildDurationChip(
                                  context, seconds, '$minutes min');
                            }),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              // Guía de respiración
              if (!_isMeditating && _meditationType.isNotEmpty)
                Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12.0, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: theme.colorScheme.primary.withOpacity(0.15),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withOpacity(0.12),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.air,
                              color: theme.colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Guía de respiración',
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                  Text(
                                    'Animación visual para respiración consciente',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.colorScheme.onSurface
                                          .withOpacity(0.7),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _showBreathingGuide,
                              onChanged: (value) async {
                                final settingsBox = Hive.isBoxOpen('settings')
                                    ? Hive.box('settings')
                                    : await Hive.openBox('settings');
                                await settingsBox.put(
                                    'meditation_show_breathing_guide', value);
                                setState(() {
                                  _showBreathingGuide = value;
                                });
                              },
                            ),
                          ],
                        ),
                        if (_meditationType == 'Sueño rapido') ...[
                          const SizedBox(height: 8),
                          const Divider(),
                          const SizedBox(height: 8),
                          // Patrón de respiración (solo para Sueño rapido)
                          Text(
                            'Patrón de respiración',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          GridView.count(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisCount: 3,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 2.2,
                            children: _breathingPatterns.map((pattern) {
                              final isSelected = _breathingPattern == pattern;
                              return InkWell(
                                onTap: () => _setBreathingPattern(pattern),
                                borderRadius: BorderRadius.circular(16),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: isSelected
                                        ? LinearGradient(
                                            colors: [
                                              theme.colorScheme.primary,
                                              theme.colorScheme.primary
                                                  .withOpacity(0.8),
                                            ],
                                          )
                                        : null,
                                    color: isSelected
                                        ? null
                                        : theme.colorScheme
                                            .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outline
                                              .withOpacity(0.2),
                                      width: isSelected ? 2 : 1,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: theme.colorScheme.primary
                                                  .withOpacity(0.3),
                                              blurRadius: 8,
                                              offset: const Offset(0, 4),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Center(
                                    child: Text(
                                      pattern,
                                      style: TextStyle(
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        fontSize: 14,
                                        color: isSelected
                                            ? theme.colorScheme.onPrimary
                                            : theme.colorScheme.onSurface,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 60,
                            child: Text(
                              _breathingPatternDescriptions[
                                      _breathingPattern] ??
                                  '',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurface
                                    .withOpacity(0.6),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Divider(),
                          const SizedBox(height: 16),
                        ],
                        // Nivel de dificultad (para todos excepto 4-7-8 de Sueño rapido)
                        if (_meditationType != 'Sueño rapido' ||
                            _breathingPattern != '4-7-8 (sueño)') ...[
                          const SizedBox(height: 8),
                          const Divider(),
                          const SizedBox(height: 8),
                          Text(
                            'Nivel de dificultad',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Ajusta la velocidad de la respiración',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color:
                                  theme.colorScheme.onSurface.withOpacity(0.6),
                            ),
                          ),
                          const SizedBox(height: 12),
                          GridView.count(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisCount: 3,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 2.2,
                            children: ['Principiante', 'Intermedio', 'Avanzado']
                                .map((level) {
                              final isSelected = _breathingLevel == level;
                              return InkWell(
                                onTap: () => _setBreathingLevel(level),
                                borderRadius: BorderRadius.circular(16),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: isSelected
                                        ? LinearGradient(
                                            colors: [
                                              theme.colorScheme.primary,
                                              theme.colorScheme.primary
                                                  .withOpacity(0.8),
                                            ],
                                          )
                                        : null,
                                    color: isSelected
                                        ? null
                                        : theme.colorScheme
                                            .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outline
                                              .withOpacity(0.2),
                                      width: isSelected ? 2 : 1,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: theme.colorScheme.primary
                                                  .withOpacity(0.3),
                                              blurRadius: 8,
                                              offset: const Offset(0, 4),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Center(
                                    child: Text(
                                      level,
                                      style: TextStyle(
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        fontSize: 14,
                                        color: isSelected
                                            ? theme.colorScheme.onPrimary
                                            : theme.colorScheme.onSurface,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

              // Temporizador y animación
              Container(
                height: _isMeditating
                    ? MediaQuery.of(context).size.height - 180
                    : 200,
                margin: _isMeditating
                    ? EdgeInsets.zero
                    : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _isMeditating
                        ? [
                            const Color(0xFF2d3561),
                            const Color(0xFF3d4a7f),
                          ]
                        : [
                            Colors.black.withOpacity(0.3),
                            Colors.black.withOpacity(0.2),
                          ],
                  ),
                  borderRadius: _isMeditating
                      ? BorderRadius.zero
                      : BorderRadius.circular(30),
                  boxShadow: _isMeditating
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.cyan.withOpacity(0.1),
                            blurRadius: 30,
                            offset: const Offset(0, 15),
                          ),
                        ],
                ),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isMeditating && _showBreathingGuide)
                        _buildBreathingAnimation()
                      else if (_isMeditating)
                        Container(
                          width: 150,
                          height: 150,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Colors.cyan.withOpacity(0.25),
                                Colors.cyan.withOpacity(0.08),
                              ],
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.self_improvement,
                              size: 60,
                              color: Colors.cyan,
                            ),
                          ),
                        ),
                      if (_isMeditating && _showBreathingGuide)
                        const SizedBox(height: 24)
                      else if (_isMeditating)
                        const SizedBox(height: 16)
                      else
                        const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 32, vertical: 16),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.4),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.cyan.withOpacity(0.5),
                            width: 2,
                          ),
                        ),
                        child: Text(
                          _formatDuration(_secondsElapsed),
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: 36,
                            letterSpacing: 3,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (_selectedDuration != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.3),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'de ${_formatDuration(_selectedDuration!)}',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: Colors.cyan,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      if (_isMeditating && _meditationType.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12.0),
                          child: Text(
                            'Meditación: $_meditationType',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: Colors.cyan,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_isMeditating) ...[
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: isDark
                                      ? [
                                          theme.colorScheme.secondaryContainer,
                                          theme.colorScheme.secondary
                                              .withOpacity(0.9),
                                        ]
                                      : [
                                          Colors.amber.shade600,
                                          Colors.amber.shade700,
                                        ],
                                ),
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.amber.withOpacity(0.5),
                                    blurRadius: 12,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                onPressed: _togglePause,
                                icon: Icon(
                                  _isPaused ? Icons.play_arrow : Icons.pause,
                                  size: 28,
                                ),
                                label: Text(
                                  _isPaused ? 'Reanudar' : 'Pausar',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 16),
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.red.shade600,
                                    Colors.red.shade700,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.red.withOpacity(0.5),
                                    blurRadius: 12,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                onPressed: () => _toggleMeditation(context),
                                icon: const Icon(Icons.stop, size: 28),
                                label: const Text(
                                  'Finalizar',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 16),
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                          ] else
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.cyan,
                                    Colors.cyan.withOpacity(0.7),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.cyan.withOpacity(0.5),
                                    blurRadius: 20,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                onPressed: () => _toggleMeditation(context),
                                icon: const Icon(Icons.play_arrow, size: 32),
                                label: Text(
                                  _selectedDuration == null
                                      ? 'Iniciar Sesión'
                                      : 'Iniciar ${_selectedDuration! ~/ 60} min',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 32, vertical: 20),
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFullscreenMode(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF2d3561),
              const Color(0xFF3d4a7f),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              const Spacer(),
              if (_showBreathingGuide)
                _buildBreathingAnimation()
              else
                Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Colors.cyan.withOpacity(0.25),
                        Colors.cyan.withOpacity(0.08),
                      ],
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.self_improvement,
                      size: 80,
                      color: Colors.cyan,
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.cyan.withOpacity(0.5),
                    width: 2,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      _formatDuration(_secondsElapsed),
                      style: theme.textTheme.displaySmall?.copyWith(
                        color: Colors.white,
                        fontSize: 36,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 3,
                      ),
                    ),
                    if (_selectedDuration != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0),
                        child: Text(
                          'de ${_formatDuration(_selectedDuration!)}',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: Colors.cyan.withOpacity(0.8),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_meditationType.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12.0),
                  child: Text(
                    'Meditación: $_meditationType',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Colors.cyan,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.cyan.withOpacity(0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isPaused ? Icons.pause_circle : Icons.play_circle,
                      color: Colors.cyan,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _isPaused ? 'Pausado' : 'En progreso',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.cyan,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.amber.shade600,
                          Colors.amber.shade700,
                        ],
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.amber.withOpacity(0.6),
                          blurRadius: 20,
                          spreadRadius: 5,
                        ),
                      ],
                    ),
                    child: IconButton(
                      onPressed: _togglePause,
                      icon: Icon(
                        _isPaused ? Icons.play_arrow : Icons.pause,
                        size: 40,
                        color: Colors.white,
                      ),
                      iconSize: 60,
                    ),
                  ),
                  const SizedBox(width: 50),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.red.shade600,
                          Colors.red.shade700,
                        ],
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.red.withOpacity(0.6),
                          blurRadius: 20,
                          spreadRadius: 5,
                        ),
                      ],
                    ),
                    child: IconButton(
                      onPressed: () => _toggleMeditation(context),
                      icon: const Icon(
                        Icons.stop,
                        size: 40,
                        color: Colors.white,
                      ),
                      iconSize: 60,
                    ),
                  ),
                ],
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBreathingAnimation() {
    return AnimatedBuilder(
      animation: _breatheController,
      builder: (context, child) {
        final config = _getBreathPatternConfig();
        final totalSeconds = config.totalSeconds.clamp(1, 60);
        final currentSecond = _breatheController.value * totalSeconds;

        _BreathPhase phase;
        double phaseProgress;
        int phaseSeconds;

        if (currentSecond < config.inhaleSeconds) {
          phase = _BreathPhase.inhale;
          phaseProgress = config.inhaleSeconds == 0
              ? 1
              : currentSecond / config.inhaleSeconds;
          phaseSeconds = config.inhaleSeconds;
        } else if (currentSecond < config.inhaleSeconds + config.holdSeconds) {
          phase = _BreathPhase.hold;
          phaseProgress = 1;
          phaseSeconds = config.holdSeconds;
        } else if (currentSecond <
            config.inhaleSeconds + config.holdSeconds + config.exhaleSeconds) {
          phase = _BreathPhase.exhale;
          final exhaleStart = config.inhaleSeconds + config.holdSeconds;
          phaseProgress = config.exhaleSeconds == 0
              ? 1
              : (currentSecond - exhaleStart) / config.exhaleSeconds;
          phaseSeconds = config.exhaleSeconds;
        } else {
          phase = _BreathPhase.hold2;
          phaseProgress = 1;
          phaseSeconds = config.holdAfterExhaleSeconds;
        }

        final minScale = 0.5;
        final maxScale = 1.0;
        double scale;
        switch (phase) {
          case _BreathPhase.inhale:
            scale = minScale + (maxScale - minScale) * phaseProgress;
            break;
          case _BreathPhase.exhale:
            scale = maxScale - (maxScale - minScale) * phaseProgress;
            break;
          case _BreathPhase.hold:
            scale = maxScale;
            break;
          case _BreathPhase.hold2:
            scale = minScale;
            break;
        }

        final phaseLabel = switch (phase) {
          _BreathPhase.inhale => 'Inhala',
          _BreathPhase.exhale => 'Exhala',
          _BreathPhase.hold || _BreathPhase.hold2 => 'Manten',
        };
        const accent = Colors.cyan;

        return Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 280 * scale,
                  height: 280 * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        accent.withOpacity(0.15),
                        accent.withOpacity(0.05),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                Container(
                  width: 240 * scale,
                  height: 240 * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: accent.withOpacity(0.4),
                      width: 2,
                    ),
                  ),
                ),
                Container(
                  width: 200 * scale,
                  height: 200 * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        accent.withOpacity(0.35),
                        accent.withOpacity(0.2),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withOpacity(0.5 * scale),
                        blurRadius: 40,
                        spreadRadius: 10,
                      ),
                    ],
                  ),
                ),
                Transform.scale(
                  scale: 0.9 + (scale * 0.1),
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent.withOpacity(0.45),
                          accent.withOpacity(0.25),
                        ],
                      ),
                      border: Border.all(
                        color: accent.withOpacity(0.8 * scale),
                        width: 3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withOpacity(0.6 * scale),
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            phase == _BreathPhase.inhale
                                ? Icons.arrow_upward_rounded
                                : phase == _BreathPhase.exhale
                                    ? Icons.arrow_downward_rounded
                                    : Icons.pause_circle_filled,
                            color: Colors.white,
                            size: 48,
                            shadows: [
                              Shadow(
                                color: accent,
                                blurRadius: 20,
                              ),
                              Shadow(
                                color: accent.withOpacity(0.8),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            phaseLabel,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                              letterSpacing: 2,
                              shadows: [
                                Shadow(
                                  color: accent,
                                  blurRadius: 15,
                                ),
                                Shadow(
                                  color: accent.withOpacity(0.8),
                                  blurRadius: 8,
                                ),
                                Shadow(
                                  color: Colors.black.withOpacity(0.5),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withOpacity(0.5),
                    Colors.black.withOpacity(0.3),
                  ],
                ),
                borderRadius: BorderRadius.circular(25),
                border: Border.all(
                  color: accent.withOpacity(0.6),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withOpacity(0.3),
                    blurRadius: 15,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.self_improvement,
                    color: accent,
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$phaseLabel ${phaseSeconds}s',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: accent,
                          letterSpacing: 1,
                        ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _showMeditationTypesInfo(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Tipos de Meditación'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: _meditationTypes.map((type) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _meditationDescriptions[type] ?? '',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        );
      },
    );
  }
}
