import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:best_u/view/workout_screens/widgets/workout_input_block.dart';

void main() {
  testWidgets('timed exercise input displays seconds and remains editable', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Row(children: [
      WorkoutInputBlock(label: 'seconds', value: '30', onTap: () => tapped = true),
    ]))));
    expect(find.text('SECONDS'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    await tester.tap(find.text('30'));
    expect(tapped, isTrue);
  });
}
