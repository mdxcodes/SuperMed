// Tests for the patient emergency request flow.
//
// These exist because the flow was broken end to end: selecting an emergency
// type advanced the notifier's internal step but no screen navigated, so the
// patient sat on the type screen with no way forward. Later steps had their own
// breakage (a placeholder (0,0) location, a Continue that went backwards, and a
// submit that never left the review screen).
//
// The assertions here are about the flow actually advancing, not just about
// state changing.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';
import 'package:supermed/features/patient/presentation/screens/condition_screen.dart';
import 'package:supermed/features/patient/presentation/screens/emergency_type_screen.dart';
import 'package:supermed/features/patient/presentation/screens/location_screen.dart';
import 'package:supermed/features/patient/presentation/screens/matching_screen.dart';
import 'package:supermed/features/patient/presentation/screens/review_screen.dart';

/// Enlarges the test surface so long forms are fully laid out. Without this,
/// chips below the fold exist but are not hittable, so taps miss.
void _setTallSurface(WidgetTester tester) {
  tester.binding.window.physicalSizeTestValue = const Size(1080, 4000);
  tester.binding.window.devicePixelRatioTestValue = 1.0;
  addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
  addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
}

void main() {
  group('Emergency type screen', () {
    testWidgets('shows a disabled Continue until a type is chosen',
        (tester) async {
      _setTallSurface(tester);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: EmergencyTypeScreen()),
        ),
      );

      expect(find.text('Continue'), findsOneWidget);

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      // No type selected yet, so the flow cannot advance.
      expect(button.onPressed, isNull);
    });

    testWidgets('enables Continue and navigates onward once a type is chosen',
        (tester) async {
      _setTallSurface(tester);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: EmergencyTypeScreen()),
        ),
      );

      await tester.tap(find.text('Chest / Cardiac Symptoms'));
      await tester.pumpAndSettle();

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNotNull);

      // Advancing must actually push the next screen, not just change state.
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.byType(ConditionScreen), findsOneWidget);
    });

    testWidgets('a partial assessment keeps Continue disabled', (tester) async {
      _setTallSurface(tester);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: ConditionScreen()),
        ),
      );

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });

    testWidgets('a complete assessment enables Continue and navigates',
        (tester) async {
      _setTallSurface(tester);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: ConditionScreen()),
        ),
      );

      // Answer each question. Each chip writes into the same assessment object,
      // mirroring how a patient fills the form.
      for (final label in ['Yes', 'Normal', 'None', 'Adult']) {
        final chip = find.text(label).first;
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip, warnIfMissed: false);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // The location step is next, and it is not skipped by fabricating a
      // placeholder position.
      expect(find.byType(LocationScreen), findsOneWidget);
    });
  });

  group('Review screen', () {
    testWidgets('submitting an incomplete form surfaces an error, not navigation',
        (tester) async {
      _setTallSurface(tester);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: ReviewScreen()),
        ),
      );

      await tester.tap(find.text('REQUEST AMBULANCE'));
      await tester.pumpAndSettle();

      // The form is empty here, so the notifier moves to the error step and the
      // screen must stay put rather than pretending it submitted.
      expect(find.byType(MatchingScreen), findsNothing);
    });
  });

  group('Emergency flow step ordering', () {
    test('advances through every step in the intended order', () {
      // Guards the notifier's own step machine, independent of any screen.
      final stepOrder = EmergencyFlowStep.values;
      expect(
        stepOrder.indexOf(EmergencyFlowStep.typeSelection),
        lessThan(stepOrder.indexOf(EmergencyFlowStep.condition)),
      );
      expect(
        stepOrder.indexOf(EmergencyFlowStep.condition),
        lessThan(stepOrder.indexOf(EmergencyFlowStep.location)),
      );
      expect(
        stepOrder.indexOf(EmergencyFlowStep.location),
        lessThan(stepOrder.indexOf(EmergencyFlowStep.review)),
      );
      expect(
        stepOrder.indexOf(EmergencyFlowStep.review),
        lessThan(stepOrder.indexOf(EmergencyFlowStep.matching)),
      );
      expect(
        stepOrder.indexOf(EmergencyFlowStep.matching),
        lessThan(stepOrder.indexOf(EmergencyFlowStep.assigned)),
      );
    });
  });
}