import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/domain/enums.dart';
import 'package:habitscape/features/habits/providers/habit_card_controller.dart';

void main() {
  test('optimistic status and undo window are owned by the ViewModel', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = habitCardControllerProvider(7);
    final vm = container.read(provider.notifier);

    vm.beginApply(LogStatus.done, LogStatus.skip);
    var state = container.read(provider);
    expect(state.optimisticDone, isTrue);
    expect(state.undoOpen, isTrue);
    expect(state.undoPrevious, LogStatus.skip);

    vm.closeUndo();
    state = container.read(provider);
    expect(state.undoOpen, isFalse);
    expect(state.undoPrevious, isNull);
  });

  test('partial increment moves the value without opening undo', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = habitCardControllerProvider(7);
    final vm = container.read(provider.notifier);

    vm.beginIncrement(
      3,
      reachedTarget: false,
      previousStatus: LogStatus.pending,
      previousValue: 0,
    );
    final state = container.read(provider);
    expect(state.optimisticValue, 3);
    expect(state.optimisticDone, isFalse);
    expect(state.undoOpen, isFalse);
  });

  test('reaching the target opens undo with the value snapshot', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = habitCardControllerProvider(7);
    final vm = container.read(provider.notifier);

    vm.beginIncrement(
      8,
      reachedTarget: true,
      previousStatus: LogStatus.pending,
      previousValue: 6,
      previousNote: 'хорошо',
    );
    var state = container.read(provider);
    expect(state.optimisticValue, 8);
    expect(state.optimisticDone, isTrue);
    expect(state.undoOpen, isTrue);
    expect(state.undoPrevious, LogStatus.pending);
    expect(state.undoPreviousValue, 6);
    expect(state.undoPreviousNote, 'хорошо');

    vm.closeUndo();
    state = container.read(provider);
    expect(state.undoOpen, isFalse);
    expect(state.undoPrevious, isNull);
    expect(state.undoPreviousValue, isNull);
    expect(state.undoPreviousNote, isNull);
    expect(state.optimisticValue, isNull);
  });

  test('failed quantified write rolls the optimistic value back', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = habitCardControllerProvider(7);
    final vm = container.read(provider.notifier);

    vm.beginIncrement(8, reachedTarget: true, previousValue: 6);
    vm.failApply();

    final state = container.read(provider);
    expect(state.optimisticValue, isNull);
    expect(state.optimisticDone, isFalse);
    expect(state.undoOpen, isFalse);
  });

  test('failed write rolls the optimistic status back', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = habitCardControllerProvider(7);

    container
        .read(provider.notifier)
        .beginApply(LogStatus.skip, LogStatus.done);
    container.read(provider.notifier).failApply();

    final state = container.read(provider);
    expect(state.optimisticDone, isFalse);
    expect(state.undoOpen, isFalse);
  });
}
