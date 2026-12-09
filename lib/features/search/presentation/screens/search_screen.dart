import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide TimeOfDay;

import '../../../../core/formatting/formatting.dart';
import '../../../../core/keys.dart';
import '../../../../core/settings/today.dart';
import '../../../../core/theme/enum_visuals.dart';
import '../../../../core/utils/date_helpers.dart';
import '../../../../domain/enums.dart';
import '../../../../domain/models/entities.dart';
import '../../../../shared/widgets/app_section_header.dart';
import '../../domain/search_all.dart';
import '../../providers/search_providers.dart';

/// Global search over habits, day moments and letters. The field writes
/// [searchQueryProvider] on every keystroke; the results below are the pure
/// [searchAll] composition, so this screen only renders and navigates.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(searchQueryProvider));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final results = ref.watch(searchResultsProvider);
    final today = ref.watch(todayDateProvider);

    return Scaffold(
      key: K.searchScreen,
      appBar: AppBar(title: const Text('Поиск')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: TextField(
              key: K.searchField,
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Привычки, моменты, письма…',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) =>
                  ref.read(searchQueryProvider.notifier).setQuery(value),
            ),
          ),
          Expanded(child: _buildBody(context, query, results, today)),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    String query,
    SearchResults results,
    DateTime today,
  ) {
    if (query.trim().isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Начните вводить — найдём привычки, моменты и письма',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (results.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Ничего не нашлось', textAlign: TextAlign.center),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        if (results.habits.isNotEmpty) ...[
          const AppSectionHeader(title: 'Привычки'),
          const SizedBox(height: 8),
          for (final habit in results.habits) _habitTile(context, habit),
        ],
        if (results.notes.isNotEmpty) ...[
          const SizedBox(height: 24),
          const AppSectionHeader(title: 'Моменты'),
          const SizedBox(height: 8),
          for (final note in results.notes) _noteTile(context, note, today),
        ],
        if (results.letters.isNotEmpty) ...[
          const SizedBox(height: 24),
          const AppSectionHeader(title: 'Письма'),
          const SizedBox(height: 8),
          for (final hit in results.letters) _letterTile(context, hit, today),
        ],
      ],
    );
  }

  Widget _habitTile(BuildContext context, Habit habit) {
    final theme = Theme.of(context);
    return ListTile(
      key: K.searchHabit(habit.id),
      leading: Icon(
        HabitIcon.fromString(habit.icon).visual.icon,
        color: theme.colorScheme.primary,
      ),
      title: Text(habit.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: habit.isArchived ? const Chip(label: Text('В архиве')) : null,
      onTap: () => context.push('/habit/${habit.id}'),
    );
  }

  Widget _noteTile(BuildContext context, DayNote note, DateTime today) {
    final theme = Theme.of(context);
    final date = formatShortDate(dateFromUnix(note.date), today: today);
    return ListTile(
      key: K.searchNote(note.date),
      leading: Icon(Icons.edit_note_outlined, color: theme.colorScheme.primary),
      title: Text(
        note.moment ?? '',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(date),
      onTap: () => context.push('/month?date=${note.date}'),
    );
  }

  Widget _letterTile(
    BuildContext context,
    LetterSearchHit hit,
    DateTime today,
  ) {
    final letter = hit.letter;
    final opensAt = formatShortDate(
      dateFromUnix(letter.deliverAt),
      today: today,
    );
    return ListTile(
      key: K.searchLetter(letter.id),
      leading: Icon(
        hit.isLocked
            ? Icons.lock_outline
            : letter.isOpened
            ? Icons.mark_email_read_outlined
            : Icons.inventory_2_outlined,
      ),
      // A locked capsule's body stays hidden until its delivery date —
      // same rule as the capsule screen; search may match it, never show it.
      title: Text(
        hit.isLocked ? 'Закрытое письмо' : letter.body,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(hit.isLocked ? 'Откроется $opensAt' : opensAt),
      onTap: () {
        if (hit.isLocked) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Это письмо ещё закрыто — откроется $opensAt'),
            ),
          );
          return;
        }
        context.push('/letter', extra: letter);
      },
    );
  }
}
