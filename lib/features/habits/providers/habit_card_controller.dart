import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/enums.dart';
import 'habit_actions.dart';

/// How long a completion/skip stays undoable on the card.
const habitUndoWindow = Duration(seconds: 5);

/// Immutable per-card state: the optimistic status and the undo window.
class HabitCardState {
  const HabitCardState({
    this.optimisticDone = false,
    this.undoOpen = false,
    this.undoPrevious,
    this.optimisticValue,
    this.undoPreviousValue,
    this.undoPreviousNote,
  });

  final bool optimisticDone;
  final bool undoOpen;
  final LogStatus? undoPrevious;

  /// Optimistic quantified value for today; null = read the live log.
  final int? optimisticValue;

  /// Quantified snapshot taken before the change that opened the undo
  /// window, restored verbatim by [HabitCardController.undo].
  final int? undoPreviousValue;
  final String? undoPreviousNote;

  HabitCardState copyWith({
    bool? optimisticDone,
    bool? undoOpen,
    LogStatus? undoPrevious,
    int? optimisticValue,
    int? undoPreviousValue,
    String? undoPreviousNote,
    bool clearPrevious = false,
    bool clearPreviousValue = false,
    bool clearOptimisticValue = false,
  }) {
    return HabitCardState(
      optimisticDone: optimisticDone ?? this.optimisticDone,
      undoOpen: undoOpen ?? this.undoOpen,
      undoPrevious: clearPrevious ? null : undoPrevious ?? this.undoPrevious,
      optimisticValue: clearOptimisticValue
          ? null
          : optimisticValue ?? this.optimisticValue,
      undoPreviousValue: clearPreviousValue
          ? null
          : undoPreviousValue ?? this.undoPreviousValue,
      undoPreviousNote: clearPreviousValue
          ? null
          : undoPreviousNote ?? this.undoPreviousNote,
    );
  }
}

/// ViewModel for one habit card. Owns the undo window and its timer; the card
/// only renders the snapshot and dispatches commands.
final habitCardControllerProvider =
    NotifierProvider.family<HabitCardController, HabitCardState, int>(
      HabitCardController.new,
    );

class HabitCardController extends Notifier<HabitCardState> {
  HabitCardController(this.habitId);

  final int habitId;
  Timer? _timer;

  @override
  HabitCardState build() {
    ref.onDispose(() => _timer?.cancel());
    return const HabitCardState();
  }

  /// Opens the undo window and applies the optimistic status.
  void beginApply(LogStatus status, LogStatus? previous) {
    _timer?.cancel();
    state = HabitCardState(
      optimisticDone: status == LogStatus.done,
      undoOpen: true,
      undoPrevious: previous,
    );
    _timer = Timer(habitUndoWindow, closeUndo);
  }

  /// Applies an optimistic quantified [newValue]. Only reaching the target
  /// opens the undo window (with the pre-change value/note snapshot); a
  /// partial change just moves the progress display.
  void beginIncrement(
    int newValue, {
    required bool reachedTarget,
    LogStatus? previousStatus,
    int? previousValue,
    String? previousNote,
  }) {
    _timer?.cancel();
    state = HabitCardState(
      optimisticDone: reachedTarget,
      optimisticValue: newValue,
      undoOpen: reachedTarget,
      undoPrevious: previousStatus,
      undoPreviousValue: previousValue,
      undoPreviousNote: previousNote,
    );
    if (reachedTarget) {
      _timer = Timer(habitUndoWindow, closeUndo);
    }
  }

  /// Rolls the optimistic status back after a failed write.
  void failApply() {
    _timer?.cancel();
    _timer = null;
    state = const HabitCardState();
  }

  void closeUndo() {
    _timer?.cancel();
    _timer = null;
    state = state.copyWith(
      undoOpen: false,
      clearPrevious: true,
      clearPreviousValue: true,
      clearOptimisticValue: true,
    );
  }

  /// Restores the pre-change status (and quantified value/note snapshot)
  /// through the shared command surface.
  Future<void> undo(int habitId) async {
    final previous = state.undoPrevious;
    final previousValue = state.undoPreviousValue;
    final previousNote = state.undoPreviousNote;
    closeUndo();
    state = state.copyWith(optimisticDone: false, clearOptimisticValue: true);
    await ref
        .read(habitActionsProvider.notifier)
        .undoTodayLog(
          habitId,
          previous: previous,
          previousValue: previousValue,
          previousNote: previousNote,
        );
  }
}
