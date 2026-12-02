import 'package:flutter/material.dart';
import 'package:rupeeledger/core/router/shell_scope.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';

/// Minimalist flat page header with optional subtitle, trailing actions,
/// and an automatic top-right menu button when inside [RupeeShellScope].
class RupeeScaffoldHeader extends StatelessWidget {
  const RupeeScaffoldHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.showMenuButton = true,
    this.padding = const EdgeInsets.fromLTRB(
      AppTheme.pageHorizontalPadding,
      12,
      AppTheme.pageHorizontalPadding,
      12,
    ),
    this.showBottomBorder = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool showMenuButton;
  final EdgeInsetsGeometry padding;
  final bool showBottomBorder;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final textTheme = Theme.of(context).textTheme;
    final shellScope = RupeeShellScope.maybeOf(context);
    final shouldShowMenu = showMenuButton && shellScope != null;

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.background,
        border: showBottomBorder
            ? Border(bottom: BorderSide(color: colors.border))
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: textTheme.headlineSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
          if (shouldShowMenu) ...[
            SizedBox(width: trailing != null ? 2 : 8),
            IconButton(
              icon: const Icon(Icons.menu),
              tooltip: 'Menu',
              color: colors.textPrimary,
              onPressed: shellScope.openMoreDrawer,
            ),
          ],
        ],
      ),
    );
  }
}
