import 'package:flutter/material.dart';

import 'theme.dart';
import 'lang.dart';

/// The brown header with a serif title (and optional sub-line / "← Back"). Its lower
/// corners are rounded; [flat] leaves them square where the page carries the header on.
class BrandAppBar extends StatelessWidget implements PreferredSizeWidget {
  const BrandAppBar({super.key, required this.title, this.subtitle, this.back = false, this.onMenu, this.flat = false});
  final bool flat;
  final String title;
  final VoidCallback? onMenu;
  final String? subtitle;
  final bool back;

  @override
  Size get preferredSize =>
      Size.fromHeight((back && subtitle != null ? 126 : back || subtitle != null ? 106 : 80) +
          90 * (scaled(WidgetsBinding.instance.platformDispatcher.textScaleFactor) - 1).clamp(0.0, 2.0));

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: brandBrown,
          borderRadius: flat ? null : const BorderRadius.vertical(bottom: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (back)
              InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                child: Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text('←  Back'.tr, style: TextStyle(fontSize: 13, color: lineColor)),
                ),
              ),
            Row(children: [
              if (onMenu != null)
                InkWell(
                  onTap: onMenu,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(Icons.menu, color: surfaceWarm),
                  ),
                ),
              Expanded(
                // one line, shrunk if it must, so the header keeps its height
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(title, style: serif(26, color: surfaceWarm)),
                ),
              ),
            ]),
            if (subtitle != null)
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: lineColor)),
          ],
        ),
      );
}

/// A rounded outlined pill, e.g. "Waiting for the workshop PC".
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, this.color, {super.key, this.fill = false});
  final String label;
  final Color color;
  final bool fill;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: fill ? color : null,
          border: Border.all(color: color, width: 1.2),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: fill ? Colors.white : color,
          ),
        ),
      );
}

/// The pale warm panel used for summaries and key actions.
class WarmCard extends StatelessWidget {
  const WarmCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surfaceWarm,
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      );
}

/// The bottom bar holding the one main action of a screen.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: lineColor)),
        ),
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: child,
      );
}
