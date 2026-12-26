import 'package:flutter/material.dart';
import '../settings/app_module.dart';
import '../../l10n/generated/app_localizations.dart';

class SpaceGrid extends StatelessWidget {
  const SpaceGrid({super.key, required this.modules, required this.open});
  final List<AppModule> modules;
  final ValueChanged<AppModule> open;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labels = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, size) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        const gap = 14.0;
        final count = size.maxWidth >= 680
            ? 4
            : size.maxWidth >= 300 && scale <= 1.25
            ? 2
            : 1;
        final width = (size.maxWidth - gap * (count - 1)) / count;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final m in modules)
              SizedBox(
                width: width,
                height: 54 + 34 * scale,
                child: Semantics(
                  button: true,
                  child: Material(
                    clipBehavior: Clip.antiAlias,
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    child: InkWell(
                      onTap: () => open(m),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,

                          children: [
                            Flexible(
                              child: Text(
                                appModuleLabel(labels, m),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w500),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              appModuleIcon(m),
                              size: 34,
                              color: colors.brightness == Brightness.dark
                                  ? Color.lerp(
                                      appModuleColor(m),
                                      Colors.white,
                                      .24,
                                    )
                                  : appModuleColor(m),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
