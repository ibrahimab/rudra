import 'package:rudra_cli/src/core/rendering/theme.dart';
import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_view_model.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/widgets/indeterminate_activity_widget.dart';
import 'package:test/test.dart';

/// Verifies reflected animation positions and fixed-width layout across
/// terminal sizes.
void main() {
  group('Animation phase contract', () {
    test('rejects negative widget phases', () {
      expect(() => IndeterminateActivityWidget(phase: -1), throwsArgumentError);
    });

    test('rejects negative view model phases', () {
      expect(() => _view_model(-1), throwsArgumentError);
    });

    test('accepts the initial phase', () {
      final model = _view_model(0);

      final widget = IndeterminateActivityWidget(phase: model.animation_phase);

      final line = widget.build(TerminalConstraints(columns: 10)).single;

      expect(line.text, '[==------]');
    });

    test('accepts phases beyond a complete animation cycle', () {
      final model = _view_model(25);

      final widget = IndeterminateActivityWidget(phase: model.animation_phase);

      final line = widget.build(TerminalConstraints(columns: 10)).single;

      expect(line.text, '[-==-----]');
    });

    test('a completely occupied track remains stationary', () {
      final constraints = TerminalConstraints(columns: 3);

      for (var phase = 0; phase < 20; phase++) {
        final widget = IndeterminateActivityWidget(phase: phase);

        expect(widget.build(constraints).single.text, '[=]');
      }
    });
  });
}

/// Creates a minimal view model using the supplied animation [phase].
TelemetryViewModel _view_model(int phase) {
  return TelemetryViewModel(
    status: 'ACTIVE',
    status_role: TerminalRole.path,
    is_active: true,
    animation_phase: phase,
    measurements: const [],
    latest_path: null,
  );
}
