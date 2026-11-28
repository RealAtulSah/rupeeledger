import 'package:flutter/material.dart';
import 'package:rupeeledger/core/theme/app_theme.dart';
import 'package:rupeeledger/core/widgets/widgets.dart';

/// Clean flat placeholder screen used while feature modules are wired in.
class FeaturePlaceholderScreen extends StatelessWidget {
  const FeaturePlaceholderScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.showAppBar = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool showAppBar;

  @override
  Widget build(BuildContext context) {
    final body = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!showAppBar)
            RupeeScaffoldHeader(
              title: title,
              subtitle: subtitle,
            ),
          Expanded(
            child: Padding(
              padding: AppTheme.pagePadding,
              child: Center(
                child: EmptyStateCard(
                  icon: icon,
                  title: title,
                  subtitle: subtitle,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (showAppBar) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: body,
      );
    }
    return Scaffold(body: body);
  }
}
