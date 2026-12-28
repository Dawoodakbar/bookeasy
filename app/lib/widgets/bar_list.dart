import 'package:material_ui/material_ui.dart';

typedef Bar = ({String label, int value, String semanticLabel});

/// Compares amounts with one bar each. Every bar has its number next to it, so
/// nothing depends on color or on guessing a length.
class BarList extends StatelessWidget {
  const BarList(this.bars, {super.key});

  final List<Bar> bars;

  @override
  Widget build(BuildContext context) {
    final most = bars.fold(1, (max, bar) => bar.value > max ? bar.value : max);
    return Table(
      columnWidths: const {
        0: IntrinsicColumnWidth(),
        1: FlexColumnWidth(),
        2: IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final bar in bars)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(bar.label, semanticsLabel: bar.semanticLabel),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: bar.value / most,
                    child: Container(
                      height: 16,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ExcludeSemantics(
                child: Text('${bar.value}', textAlign: TextAlign.end),
              ),
            ],
          ),
      ],
    );
  }
}
