import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/models/migration_models.dart';
import 'package:todo_app/widgets/auth_widgets.dart';

/// Prompts the authenticated user once to safely migrate existing local
/// GetStorage records to their Supabase account without deleting local data.
Future<void> showLocalDataMigrationDialog(
  BuildContext context, {
  required String userId,
  required MigrationController migrationController,
}) async {
  final summary = migrationController.detectLocalDataSummary();
  if (!summary.hasAnyData) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => Obx(() {
      final migrating = migrationController.isMigrating.value;
      final cp = migrationController.checkpoint.value;
      final progress = migrationController.progressLabel.value;
      final completed = cp?.status == MigrationStatus.verifiedCompleted;
      final failed = cp?.status == MigrationStatus.failed;

      return AlertDialog(
        title: Row(
          children: [
            const Icon(
              Icons.cloud_upload_outlined,
              color: MyLedgerTheme.primaryPurple,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                completed
                    ? 'Migration Complete'
                    : 'Sync Existing Device Records?',
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!completed) ...[
              const Text(
                'We found existing offline records on this device. Would you like to link and upload them to your Due and Dough account?',
              ),
              const SizedBox(height: 12),
              _countRow('Tasks', summary.taskCount),
              _countRow('Income entries', summary.incomeCount),
              _countRow('Expenses', summary.expenseCount),
              _countRow('Borrowed money', summary.borrowedCount),
              _countRow('Money to receive', summary.moneyToReceiveCount),
              const SizedBox(height: 10),
              Text(
                'Your local data is preserved and will not be overwritten or deleted.',
                style: Theme.of(dialogCtx).textTheme.bodySmall?.copyWith(
                  color: MyLedgerTheme.subtitleInk,
                ),
              ),
            ] else
              const Text(
                'All local records were uploaded and verified in your account. Your local data remains safely preserved.',
              ),
            if (migrating) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(progress, style: Theme.of(dialogCtx).textTheme.bodySmall),
            ],
            if (failed && cp?.lastError != null) ...[
              const SizedBox(height: 12),
              AuthStatusBanner(
                message: 'Interrupted: ${cp!.lastError}',
                isError: true,
              ),
            ],
          ],
        ),
        actions: [
          if (!migrating && !completed)
            TextButton(
              onPressed: () {
                migrationController.dismissPromptForSession(userId);
                Navigator.of(dialogCtx).pop();
              },
              child: const Text('Not Now'),
            ),
          if (!completed)
            FilledButton(
              onPressed: migrating
                  ? null
                  : () => migrationController.runMigration(userId),
              style: FilledButton.styleFrom(
                backgroundColor: MyLedgerTheme.primaryPurple,
              ),
              child: Text(failed ? 'Retry Migration' : 'Migrate Now'),
            )
          else
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: MyLedgerTheme.primaryPurple,
              ),
              child: const Text('Done'),
            ),
        ],
      );
    }),
  );
}

Widget _countRow(String label, int count) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 2),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(fontSize: 13)),
      Text(
        '$count',
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          color: MyLedgerTheme.darkPurple,
        ),
      ),
    ],
  ),
);
