import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../colors.dart';
import '../../config/app_config.dart';

typedef MailLauncher = Future<bool> Function(Uri uri);

Future<bool> _defaultMailLauncher(Uri uri) => launchUrl(uri);

class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key, this.launcher = _defaultMailLauncher});

  final MailLauncher launcher;

  static const _subject = 'Ora Forma support';

  static const _faqs = <({String question, String answer})>[
    (
      question: 'How do I add or change my habits?',
      answer:
          'Open Profile, then Manage Habits. You can add, edit, archive, and '
          'restore habits there.',
    ),
    (
      question: 'What does Reset Progress do?',
      answer:
          'It permanently deletes your saved habit completions and progress '
          'history. Your habit list stays as it is.',
    ),
    (
      question: 'How do I sign out?',
      answer: 'Open Profile and tap Sign out in the Account section.',
    ),
    (
      question: 'Something is not working. What should I do?',
      answer:
          'Email us and describe what happened and what you were doing. '
          'Please do not include your password.',
    ),
  ];

  Future<void> _contactSupport(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.parse(
      'mailto:${AppConfig.supportEmail}'
      '?subject=${Uri.encodeComponent(_subject)}',
    );

    var launched = false;
    try {
      launched = await launcher(uri);
    } catch (_) {
      launched = false;
    }
    if (launched) return;

    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'No email app found. Support address: ${AppConfig.supportEmail}',
        ),
        action: SnackBarAction(
          label: 'Copy',
          onPressed: () {
            Clipboard.setData(
              const ClipboardData(text: AppConfig.supportEmail),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: OraColors.background,
      appBar: AppBar(title: const Text('Help & Support')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          children: [
            Card(
              color: OraColors.surface,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Contact support',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: OraColors.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Questions, problems, or feedback? Send us an email at '
                      '${AppConfig.supportEmail}.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: OraColors.muted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _contactSupport(context),
                      icon: const Icon(Icons.mail_outline_rounded),
                      label: const Text('Email support'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Frequently asked questions',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: OraColors.text,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: OraColors.surface,
              child: Column(
                children: [
                  for (final faq in _faqs)
                    ExpansionTile(
                      title: Text(
                        faq.question,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          faq.answer,
                          style: textTheme.bodyMedium?.copyWith(
                            color: OraColors.muted,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
