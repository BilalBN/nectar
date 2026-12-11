// Business development: work quoted but not approved yet. Kept apart from
// Profit and loss, which counts only real, approved work.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../info.dart';
import '../theme.dart';
import '../widgets.dart';
import 'common.dart';
import 'pages.dart';

class PipelinePage extends StatelessWidget {
  const PipelinePage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final f = s.biz;
    final b = s.bizBook;
    final today = s.today;
    // Quoted lines, per project: (price, profit).
    final quoted = <String, (Paise, Paise)>{};
    for (final l in b.lines) {
      if (l.status != LineStatus.quoted && l.status != LineStatus.deferred) {
        continue;
      }
      final q = quoted[l.projectId] ?? (0, 0);
      quoted[l.projectId] = (q.$1 + l.selling, q.$2 + l.selling - l.cost);
    }
    final estimates =
        f.projects.values
            .where((p) => f.stageOf(p.project.id) == ProjectStage.estimate)
            .toList()
          ..sort(
            (a, c) => (quoted[c.project.id]?.$1 ?? 0).compareTo(
              quoted[a.project.id]?.$1 ?? 0,
            ),
          );
    final extra =
        f.projects.values
            .where(
              (p) =>
                  f.stageOf(p.project.id) != ProjectStage.estimate &&
                  f.stageOf(p.project.id) != ProjectStage.cancelled &&
                  (quoted[p.project.id]?.$1 ?? 0) > 0,
            )
            .toList()
          ..sort(
            (a, c) => (quoted[c.project.id]?.$1 ?? 0).compareTo(
              quoted[a.project.id]?.$1 ?? 0,
            ),
          );
    Paise total(List<ProjectFigures> l, Paise Function((Paise, Paise)) g) =>
        l.fold(0, (a, p) => a + g(quoted[p.project.id] ?? (0, 0)));
    final value = total(estimates, (q) => q.$1);
    final profit = total(estimates, (q) => q.$2);
    final extraValue = total(extra, (q) => q.$1);
    Paise most(List<ProjectFigures> l) => l.fold(
      0,
      (a, p) =>
          (quoted[p.project.id]?.$1 ?? 0) > a ? quoted[p.project.id]!.$1 : a,
    );

    Widget row(ProjectFigures p, Paise top, {required bool running}) {
      final q = quoted[p.project.id] ?? (0, 0);
      final age = p.project.start == null
          ? null
          : today.difference(p.project.start!).inDays;
      return InkWell(
        key: Key('pipe-${p.project.id}'),
        onTap: () => s.goBiz(BizSection.projects, project: p.project.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${p.project.code} · ${p.project.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Chip2.entity(p.project.company ?? '-'),
                  const SizedBox(width: 12),
                  CountUp(
                    q.$1,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              GrowBar(
                share: top == 0 ? 0 : q.$1 / top,
                color: const Color(0xFF6F86C4),
                height: 6,
              ),
              const SizedBox(height: 4),
              muted(
                [
                  if (p.project.client != null) p.project.client!,
                  'profit ${money(q.$2)}',
                  if (age != null && age >= 0)
                    '${running ? 'started' : 'quoted'} '
                        '${age == 0 ? 'today' : '$age days ago'}',
                ].join(' · '),
                size: 12,
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: bizPad(context),
      children: [
        const PageHeader('Pipeline'),
        TileGrid(
          tiles: [
            StatTile(
              key: const Key('pipeCount'),
              label: 'Estimates out',
              value: '${estimates.length}',
              info:
                  'Quoted to the client, not approved yet. Not counted in '
                  'Profit and loss until approved.',
            ),
            StatTile(
              key: const Key('pipeValue'),
              label: 'Quoted',
              value: money(value),
              amount: value,
              footnote: const Text('Before GST'),
            ),
            StatTile(
              key: const Key('pipeProfit'),
              label: 'Profit if approved',
              value: money(profit),
              amount: profit,
              footnote: Text(
                value == 0 ? ' ' : '${pct(profit / value)} margin',
              ),
            ),
            StatTile(
              key: const Key('pipeExtra'),
              label: 'Extra scope quoted',
              value: money(extraValue),
              amount: extraValue,
              info: 'More work quoted on projects that are already running.',
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionTitle(
          'Estimates',
          info:
              'When the client approves, mark the lines Approved or the '
              'project Confirmed. It moves into Profit and loss.',
          trailing: TextButton.icon(
            key: const Key('newEstimate'),
            onPressed: () => s.goBiz(BizSection.projects),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('New'),
          ),
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: estimates.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: EmptyNote('No estimates waiting.'),
                )
              : Column(
                  children: [
                    for (final (i, p) in estimates.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      row(p, most(estimates), running: false),
                    ],
                  ],
                ),
        ),
        if (extra.isNotEmpty) ...[
          const SizedBox(height: 20),
          const SectionTitle('Extra scope on running projects'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (i, p) in extra.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  row(p, most(extra), running: true),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Approved work and profit are in Profit and loss.',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ),
      ],
    );
  }
}
