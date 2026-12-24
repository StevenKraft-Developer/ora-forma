import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../colors.dart';

typedef PackageInfoLoader = Future<PackageInfo> Function();

Future<void> showAboutOraFormaSheet(
  BuildContext context, {
  PackageInfoLoader loader = PackageInfo.fromPlatform,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => AboutOraFormaContent(loader: loader),
  );
}

class AboutOraFormaContent extends StatefulWidget {
  const AboutOraFormaContent({
    super.key,
    this.loader = PackageInfo.fromPlatform,
  });

  final PackageInfoLoader loader;

  @override
  State<AboutOraFormaContent> createState() => _AboutOraFormaContentState();
}

class _AboutOraFormaContentState extends State<AboutOraFormaContent> {
  late final Future<PackageInfo> _info = widget.loader();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'About Ora Forma',
            style: textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: OraColors.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Ora Forma is your Catholic habit companion for consistency, '
            'discipline, and formation.',
            style: textTheme.bodyMedium?.copyWith(
              color: OraColors.muted,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<PackageInfo>(
            future: _info,
            builder: (context, snapshot) {
              final String label;
              if (snapshot.hasError) {
                label = 'Version unavailable';
              } else if (!snapshot.hasData) {
                label = 'Version loading…';
              } else {
                final info = snapshot.data!;
                label = info.buildNumber.isEmpty
                    ? 'Version ${info.version}'
                    : 'Version ${info.version} (${info.buildNumber})';
              }
              return Text(
                label,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: OraColors.text,
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ),
        ],
      ),
    );
  }
}
