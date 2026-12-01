import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/work_state.dart';
import '../../data/providers.dart';
import '../../domain/date_ranges.dart';
import '../../domain/durations.dart';
import '../../domain/money.dart';
import '../../domain/models.dart';
import '../../domain/projects.dart';
import '../../domain/reports.dart';
import '../common/approval_widgets.dart';
import '../common/csv_export.dart';
import '../common/format.dart';
import '../common/widgets.dart';
import '../placeholder/placeholder_screens.dart';
import '../reports/report_widgets.dart';
import '../timer/entry_editor.dart';
import '../timer/timer_actions.dart';

/// One person's entries starting in a range (admins reading the team).
final personEntriesProvider =
    StreamProvider.family<List<TimeEntry>, (String, DateRange)>((ref, key) {
      final orgId = ref.watch(workContextProvider.select((c) => c?.orgId));
      if (orgId == null) return Stream.value(const []);
      final (uid, range) = key;
      return ref
          .watch(entriesRepositoryProvider)
          .watchEntries(orgId, uid: uid, from: range.start, to: range.end);
    });

/// Team (spec §5.5, admins and the owner): totals from the monthly
/// summaries, a people table with everyone active (even at zero), one
/// person's entries, chart, project table and team CSV.
class TeamScreen extends ConsumerStatefulWidget {
  const TeamScreen({super.key});

  @override
  ConsumerState<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends ConsumerState<TeamScreen> {
  ReportRange? _range;
  String? _project;
  String? _person;
  bool _exporting = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ctx = ref.watch(workContextProvider);
    if (ctx == null) return const TeamPlaceholder();
    if (!ctx.isAdmin) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l10n.teamAdminsOnly, textAlign: TextAlign.center),
        ),
      );
    }
    final range =
        _range ??
        ReportRange.preset(
          RangePreset.thisMonth,
          weekStart: ctx.settings.weekStart,
        );
    final state = ref.watch(teamCellsProvider(range.range));
    final members = ref.watch(orgMembersProvider(ctx.orgId)).value ?? const [];
    final projects = ref.watch(projectsByIdProvider);
    final byUid = {for (final m in members) m.uid: m};

    final projectCells = (state.value ?? const <ReportCell>[])
        .where((c) => cellMatchesProject(c, _project))
        .toList();
    final cells = _person == null
        ? projectCells
        : projectCells.where((c) => c.uid == _person).toList();
    final perPerson = cellTotalsByPersonProject(projectCells);

    // Everyone active, plus anyone else with hours in the range.
    final uids = {
      ...members.where((m) => m.isActive).map((m) => m.uid),
      ...perPerson.keys,
    };
    String nameOf(String uid) => byUid[uid]?.displayName ?? l10n.formerMember;
    String sortKey(String uid) {
      final m = byUid[uid];
      return m == null ? '￿' : '${m.lastName} ${m.firstName}'.toLowerCase();
    }

    final people = uids.toList()
      ..sort((a, b) => sortKey(a).compareTo(sortKey(b)));
    String projectNameOf(String? id) => projectLabel(l10n, projects[id], id);
    // Each person's current rates; admins may read them (firestore.rules).
    final rates = <String, Map<String, ProjectRate>>{
      for (final uid in people)
        uid: ref.watch(memberRatesProvider((ctx.orgId, uid))).value ?? const {},
    };

    // An admin sets a member's rate for a project (D-055).
    Future<void> editRate(String uid, String projectKey) => editMemberRate(
      context,
      ref,
      uid: uid,
      name: nameOf(uid),
      projectName: projectNameOf(
        projectKey == noProjectKey ? null : projectKey,
      ),
      current: rates[uid]?[projectKey] ?? ProjectRate(projectId: projectKey),
      currency: ctx.currency,
    );

    Future<void> export({required bool summary}) async {
      setState(() => _exporting = true);
      try {
        final entries =
            (await ref
                    .read(entriesRepositoryProvider)
                    .watchEntries(
                      ctx.orgId,
                      uid: _person,
                      from: range.range.start,
                      to: range.range.end,
                    )
                    .first)
                .where((e) => matchesProject(e, _project));
        final csvPeople = <String, CsvPerson>{
          for (final m in members)
            m.uid: (
              firstName: m.firstName,
              lastName: m.lastName,
              email: m.email,
            ),
        };
        final csv = summary
            ? teamSummaryCsv(
                uids: _person == null ? people : [_person!],
                entries: entries,
                people: csvPeople,
                rates: rates,
                projectName: projectNameOf,
                settings: ctx.settings,
                labels: TeamCsvLabels(
                  person: l10n.person,
                  email: l10n.csvEmail,
                  project: l10n.project,
                  workRate: l10n.workRate,
                  standbyRate: l10n.standbyRate,
                  work: l10n.typeWork,
                  standby: l10n.typeStandby,
                  total: l10n.total,
                  hours: l10n.csvHours,
                  entries: l10n.entries,
                  amount: l10n.amount,
                  totalRow: l10n.total,
                  formerMember: l10n.formerMember,
                ),
              )
            : entriesCsv(
                entries: entries,
                projects: projects,
                settings: ctx.settings,
                labels: csvLabels(l10n),
                people: csvPeople,
              );
        if (!context.mounted) return;
        await ref
            .read(csvSaverProvider)
            .save(
              context,
              csvFileName(
                summary ? 'team-summary' : 'team-entries',
                range.range.start,
                range.lastDay,
              ),
              csv,
            );
      } catch (e) {
        if (context.mounted) showError(context, l10n.error(e));
      } finally {
        if (mounted) setState(() => _exporting = false);
      }
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        RangeBar(
          value: range,
          weekStart: ctx.settings.weekStart,
          onChanged: (r) => setState(() => _range = r),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: ProjectFilterField(
                value: _project,
                projects: projects.values.toList(),
                onChanged: (p) => setState(() => _project = p),
              ),
            ),
            SizedBox(
              width: 260,
              child: _PersonFilter(
                value: _person,
                people: people,
                nameOf: nameOf,
                onChanged: (p) => setState(() => _person = p),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _exporting ? null : () => export(summary: true),
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download),
              label: Text(l10n.exportTeamCsv),
            ),
            OutlinedButton.icon(
              onPressed: _exporting ? null : () => export(summary: false),
              icon: const Icon(Icons.list_alt),
              label: Text(l10n.exportTeamEntriesCsv),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (state.isLoading && !state.hasValue)
          const Center(child: CircularProgressIndicator())
        else ...[
          ReportTiles(totals: totalsOfCells(cells), currency: ctx.currency),
          const SizedBox(height: 16),
          if (ratesToReview(rates, projects).isNotEmpty) ...[
            SectionHeader(
              l10n.teamRatesToReview(ratesToReview(rates, projects).length),
            ),
            Card(
              child: _RatesToReview(
                items: ratesToReview(rates, projects),
                nameOf: nameOf,
                projectName: projectNameOf,
                currency: ctx.currency,
                writable: ctx.writable,
                onEdit: (item) => editRate(item.uid, item.rate.projectId),
              ),
            ),
          ],
          SectionHeader(l10n.teamPeople),
          Card(
            child: _PeopleTable(
              rows: teamRows(
                uids: people,
                totals: perPerson,
                projectName: projectNameOf,
              ),
              rates: rates,
              nameOf: nameOf,
              projectName: projectNameOf,
              selected: _person,
              currency: ctx.currency,
              onEditRate: ctx.writable
                  ? (r) => editRate(r.uid, r.projectId ?? noProjectKey)
                  : null,
              onSelect: (uid) =>
                  setState(() => _person = _person == uid ? null : uid),
            ),
          ),
          if (_person != null) ...[
            SectionHeader(l10n.teamEntriesOf(nameOf(_person!))),
            Card(
              child: _PersonEntries(
                uid: _person!,
                name: nameOf(_person!),
                range: range.range,
                project: _project,
              ),
            ),
          ],
          if (cells.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                child: ReportChart(
                  cells: cells,
                  range: range.range,
                  projects: projects,
                  weekStart: ctx.settings.weekStart,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: ProjectTable(
                cells: cells,
                projects: projects,
                currency: ctx.currency,
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (hasUnapprovedRates(rates, perPerson))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                l10n.teamUnapprovedNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Text(
            l10n.teamSummariesNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _PersonFilter extends StatelessWidget {
  const _PersonFilter({
    required this.value,
    required this.people,
    required this.nameOf,
    required this.onChanged,
  });

  final String? value;
  final List<String> people;
  final String Function(String) nameOf;
  final ValueChanged<String?> onChanged;

  static const _everyone = '\u0000everyone';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DropdownButtonFormField<String>(
      key: ValueKey(value),
      initialValue: value != null && people.contains(value) ? value : _everyone,
      isExpanded: true,
      decoration: InputDecoration(labelText: l10n.person, isDense: true),
      onChanged: (v) => onChanged(v == _everyone ? null : v),
      items: [
        DropdownMenuItem(value: _everyone, child: Text(l10n.everyone)),
        for (final uid in people)
          DropdownMenuItem(
            value: uid,
            child: Text(nameOf(uid), overflow: TextOverflow.ellipsis),
          ),
      ],
    );
  }
}

/// One row per person and project (a person without hours once, with
/// "—"): Work, Standby, Total, Entries, the member's current rates, Amount,
/// and a Total row (D-044).
class _PeopleTable extends StatelessWidget {
  const _PeopleTable({
    required this.rows,
    required this.rates,
    required this.nameOf,
    required this.projectName,
    required this.selected,
    required this.currency,
    required this.onSelect,
    this.onEditRate,
  });

  final List<TeamRow> rows;
  final Map<String, Map<String, ProjectRate>> rates;
  final String Function(String) nameOf;
  final String Function(String?) projectName;
  final String? selected;
  final String currency;
  final ValueChanged<String> onSelect;

  /// Admins: edit the rate of a row with hours; `null` when read-only.
  final ValueChanged<TeamRow>? onEditRate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    const num = TextStyle(fontFeatures: tabularFigures);
    const bold = TextStyle(
      fontFeatures: tabularFigures,
      fontWeight: FontWeight.bold,
    );
    final all = Totals();
    for (final r in rows) {
      all.addTotals(r.totals);
    }
    ProjectRate? rateOf(TeamRow r) {
      if (!r.hasHours) return null;
      return rates[r.uid]?[r.projectId ?? noProjectKey];
    }

    String rateText(int? minor) =>
        minor == null || minor == 0 ? '—' : money(context, minor, currency);
    final warn = context.statusColors.standby;
    Widget marked(String text, TextStyle style, bool approved) => approved
        ? Text(text, style: style)
        : Tooltip(
            message: l10n.rateNotApproved,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.warning_amber_rounded, size: 16, color: warn),
                const SizedBox(width: 4),
                Text(text, style: style),
              ],
            ),
          );
    bool approvedOf(TeamRow r) =>
        !r.hasHours || rateApproved(rates[r.uid] ?? const {}, r.projectId);
    // Rate cells of rows with hours open the rate editor (admins).
    DataCell rateCell(TeamRow r, String text) {
      final edit = r.hasHours ? onEditRate : null;
      return DataCell(
        marked(text, num, approvedOf(r)),
        showEditIcon: edit != null,
        onTap: edit == null ? null : () => edit(r),
      );
    }

    List<DataCell> figures(Totals t, TextStyle style) => [
      DataCell(Text(formatHoursMinutes(t.workMin), style: style)),
      DataCell(Text(formatHoursMinutes(t.standbyMin), style: style)),
      DataCell(Text(formatHoursMinutes(t.totalMin), style: style)),
      DataCell(Text('${t.count}', style: style)),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columnSpacing: 24,
        columns: [
          DataColumn(label: Text(l10n.person)),
          DataColumn(label: Text(l10n.project)),
          DataColumn(label: Text(l10n.typeWork), numeric: true),
          DataColumn(label: Text(l10n.typeStandby), numeric: true),
          DataColumn(label: Text(l10n.total), numeric: true),
          DataColumn(label: Text(l10n.entries), numeric: true),
          DataColumn(label: Text(l10n.workRate), numeric: true),
          DataColumn(label: Text(l10n.standbyRate), numeric: true),
          DataColumn(label: Text(l10n.amount), numeric: true),
        ],
        rows: [
          for (final r in rows)
            DataRow(
              selected: r.uid == selected,
              onSelectChanged: (_) => onSelect(r.uid),
              cells: [
                DataCell(Text(nameOf(r.uid))),
                DataCell(Text(r.hasHours ? projectName(r.projectId) : '—')),
                ...figures(r.totals, num),
                rateCell(r, rateText(rateOf(r)?.workRateMinor)),
                rateCell(r, rateText(rateOf(r)?.standbyRateMinor)),
                DataCell(
                  marked(
                    money(context, r.totals.amountMinor, currency),
                    num,
                    approvedOf(r),
                  ),
                ),
              ],
            ),
          DataRow(
            cells: [
              DataCell(Text(l10n.total, style: bold)),
              const DataCell(Text('')),
              ...figures(all, bold),
              const DataCell(Text('')),
              const DataCell(Text('')),
              DataCell(
                Text(money(context, all.amountMinor, currency), style: bold),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Date, times, project, type, description, duration, rate, amount, and
/// Edit: admins can change the entry; the person sees who did it (D-051).
class _PersonEntries extends ConsumerWidget {
  const _PersonEntries({
    required this.uid,
    required this.name,
    required this.range,
    required this.project,
  });

  final String uid;
  final String name;
  final DateRange range;
  final String? project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ctx = ref.watch(workContextProvider)!;
    final projects = ref.watch(projectsByIdProvider);
    final state = ref.watch(personEntriesProvider((uid, range)));
    final entries = (state.value ?? const <TimeEntry>[])
        .where((e) => matchesProject(e, project))
        .toList();
    final time = timeFormat(context, use24h: ctx.settings.use24h);
    const num = TextStyle(fontFeatures: tabularFigures);
    if (state.isLoading && !state.hasValue) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(l10n.reportEmpty),
      );
    }
    final actions = ref.read(timerActionsProvider);
    final open = entries.where((e) => !e.isApproved).toList();
    Future<void> guard(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        if (context.mounted) showError(context, l10n.error(e));
      }
    }

    Future<void> approveAll() async {
      if (!await _confirmApprove(context, open.length, name)) return;
      await guard(() => actions.setApproved(open, approved: true));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.entriesApproved)));
      }
    }

    final table = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 20,
        columns: [
          DataColumn(label: Text(l10n.csvDate)),
          DataColumn(label: Text(l10n.time)),
          DataColumn(label: Text(l10n.project)),
          DataColumn(label: Text(l10n.csvType)),
          DataColumn(label: Text(l10n.description)),
          DataColumn(label: Text(l10n.duration), numeric: true),
          DataColumn(label: Text(l10n.rate), numeric: true),
          DataColumn(label: Text(l10n.amount), numeric: true),
          DataColumn(label: Text(l10n.approvalStatus)),
          if (ctx.writable) DataColumn(label: Text(l10n.edit)),
        ],
        rows: [
          for (final e in entries)
            DataRow(
              cells: [
                DataCell(Text(dateLabel(context, e.start))),
                DataCell(
                  Text(
                    '${time.format(e.start)}–${time.format(e.end)}',
                    style: num,
                  ),
                ),
                DataCell(
                  Text(projectLabel(l10n, projects[e.projectId], e.projectId)),
                ),
                DataCell(
                  Text(
                    e.type == EntryType.work ? l10n.typeWork : l10n.typeStandby,
                  ),
                ),
                DataCell(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (e.edit case final edit?) ...[
                          Tooltip(
                            message: [
                              l10n.editedBy(edit.byName),
                              if (edit.comment.isNotEmpty) edit.comment,
                            ].join(': '),
                            child: Icon(
                              Icons.edit_note,
                              size: 18,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            e.description,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DataCell(Text(formatHoursMinutes(e.durationMin), style: num)),
                DataCell(
                  Text(money(context, e.rateMinor, ctx.currency), style: num),
                ),
                DataCell(
                  Text(money(context, e.amountMinor, ctx.currency), style: num),
                ),
                DataCell(
                  e.approval == null
                      ? StatusPill(
                          icon: Icons.hourglass_top,
                          label: l10n.ratePending,
                          color: context.statusColors.standby,
                        )
                      : ApprovedPill(approval: e.approval!),
                ),
                if (ctx.writable)
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: l10n.entryEdit,
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () =>
                              editEntry(context, ref, e, ownerName: name),
                        ),
                        if (e.isApproved)
                          IconButton(
                            tooltip: l10n.entryReopen,
                            icon: const Icon(Icons.lock_open_outlined),
                            onPressed: () => guard(
                              () => actions.setApproved([e], approved: false),
                            ),
                          )
                        else
                          IconButton(
                            tooltip: l10n.entryApprove,
                            icon: Icon(
                              Icons.check_circle_outline,
                              color: context.statusColors.work,
                            ),
                            onPressed: () => guard(
                              () => actions.setApproved([e], approved: true),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l10n.approvalProgress(
                  entries.length - open.length,
                  entries.length,
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (ctx.writable && open.isNotEmpty)
                FilledButton.icon(
                  onPressed: approveAll,
                  icon: const Icon(Icons.lock_outline),
                  label: Text(l10n.approveAll(open.length)),
                ),
            ],
          ),
        ),
        table,
      ],
    );
  }
}

/// A member's rate waiting for an admin.
typedef RateToReview = ({String uid, ProjectRate rate});

/// Pending, non-zero rates of [rates] (by member) for projects that still
/// exist. Rejected ones wait for the member to set a new rate.
List<RateToReview> ratesToReview(
  Map<String, Map<String, ProjectRate>> rates,
  Map<String, Project> projects,
) => [
  for (final MapEntry(key: uid, value: byProject) in rates.entries)
    for (final r in byProject.values)
      if (r.status == RateStatus.pending &&
          !r.isEmpty &&
          (r.projectId == noProjectKey ||
              (projects[r.projectId]?.deleted == false)))
        (uid: uid, rate: r),
];

/// Some hours in [totals] use a rate that is not approved.
bool hasUnapprovedRates(
  Map<String, Map<String, ProjectRate>> rates,
  PersonProjectTotals totals,
) => totals.entries.any(
  (p) => p.value.keys.any(
    (projectId) => !rateApproved(rates[p.key] ?? const {}, projectId),
  ),
);

/// Pending rates with Approve and Reject (with an optional reason).
class _RatesToReview extends ConsumerWidget {
  const _RatesToReview({
    required this.items,
    required this.nameOf,
    required this.projectName,
    required this.currency,
    required this.writable,
    required this.onEdit,
  });

  final List<RateToReview> items;
  final String Function(String) nameOf;
  final String Function(String?) projectName;
  final String currency;
  final bool writable;
  final ValueChanged<RateToReview> onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    Future<void> review(RateToReview item, {required bool approved}) async {
      var comment = '';
      if (!approved) {
        final reason = await _askReason(context, nameOf(item.uid));
        if (reason == null) return;
        comment = reason;
      }
      try {
        await ref
            .read(timerActionsProvider)
            .reviewRate(
              item.uid,
              item.rate,
              approved: approved,
              comment: comment,
            );
      } catch (e) {
        if (context.mounted) showError(context, l10n.error(e));
      }
    }

    String rate(int minor) =>
        minor == 0 ? '—' : '${money(context, minor, currency)}/h';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A narrow phone has no room for a pill, text and two buttons in
        // one row (a ListTile squeezed the name to one letter per line), so
        // the buttons go under the text.
        for (final item in items)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${nameOf(item.uid)} · ${projectName(item.rate.projectId == noProjectKey ? null : item.rate.projectId)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${l10n.typeWork} ${rate(item.rate.workRateMinor)} · '
                      '${l10n.typeStandby} ${rate(item.rate.standbyRateMinor)}',
                      style: const TextStyle(fontFeatures: tabularFigures),
                    ),
                    RateStatusPill(rate: item.rate),
                  ],
                ),
                if (writable)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () => onEdit(item),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(l10n.edit),
                        ),
                        OutlinedButton(
                          onPressed: () => review(item, approved: false),
                          child: Text(l10n.rateReject),
                        ),
                        FilledButton(
                          onPressed: () => review(item, approved: true),
                          child: Text(l10n.rateApprove),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The reason for rejecting [name]'s rate; `null` when cancelled.
Future<String?> _askReason(BuildContext context, String name) {
  final l10n = context.l10n;
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.rateRejectTitle(name)),
      content: SizedBox(
        width: 400,
        child: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          decoration: InputDecoration(
            labelText: l10n.rateRejectReason,
            helperText: l10n.rateRejectHelp(name),
            helperMaxLines: 3,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: Text(l10n.rateReject),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

/// Asks before approving [count] entries of [name].
Future<bool> _confirmApprove(
  BuildContext context,
  int count,
  String name,
) async {
  final l10n = context.l10n;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.approveAllTitle(count, name)),
      content: Text(l10n.approveAllBody(name)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.lock_outline),
          onPressed: () => Navigator.pop(context, true),
          label: Text(l10n.rateApprove),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// An admin sets member [uid]'s rate for one project; saved approved
/// (D-055). Unapproved entries of that project follow it (D-054).
Future<void> editMemberRate(
  BuildContext context,
  WidgetRef ref, {
  required String uid,
  required String name,
  required String projectName,
  required ProjectRate current,
  required String currency,
}) async {
  final result = await showDialog<ProjectRate>(
    context: context,
    builder: (_) => _RateDialog(
      name: name,
      projectName: projectName,
      current: current,
      currency: currency,
    ),
  );
  if (result == null) return;
  try {
    await ref.read(timerActionsProvider).setMemberRate(uid, result);
  } catch (e) {
    if (context.mounted) showError(context, context.l10n.error(e));
  }
}

class _RateDialog extends StatefulWidget {
  const _RateDialog({
    required this.name,
    required this.projectName,
    required this.current,
    required this.currency,
  });

  final String name;
  final String projectName;
  final ProjectRate current;
  final String currency;

  @override
  State<_RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<_RateDialog> {
  final _form = GlobalKey<FormState>();
  late final _work = TextEditingController(
    text: formatMinorPlain(widget.current.workRateMinor),
  );
  late final _standby = TextEditingController(
    text: formatMinorPlain(widget.current.standbyRateMinor),
  );

  @override
  void dispose() {
    _work.dispose();
    _standby.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      ProjectRate(
        projectId: widget.current.projectId,
        workRateMinor: parseRateMinor(_work.text)!,
        standbyRateMinor: parseRateMinor(_standby.text)!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget field(TextEditingController c, String label, {bool last = false}) =>
        TextFormField(
          controller: c,
          autofocus: !last,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onFieldSubmitted: last ? (_) => _submit() : null,
          // The iPhone number pad has no Done key.
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          style: const TextStyle(fontFeatures: tabularFigures),
          validator: (v) =>
              parseRateMinor(v ?? '') == null ? l10n.rateInvalid : null,
          decoration: InputDecoration(
            labelText: label,
            suffixText: l10n.perHour(widget.currency),
            errorMaxLines: 2,
          ),
        );
    return AlertDialog(
      title: Text(l10n.rateEditTitle(widget.name)),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.projectName,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              field(_work, l10n.workRate),
              const SizedBox(height: 12),
              field(_standby, l10n.standbyRate, last: true),
              const SizedBox(height: 12),
              Text(
                l10n.rateEditHelp(widget.name),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l10n.rateSaveApprove)),
      ],
    );
  }
}
