import 'package:flutter/material.dart';

import 'work_strings.dart';
import 'work_upload_state.dart';

class WorkUploadPanel extends StatelessWidget {
  const WorkUploadPanel({
    super.key,
    required this.state,
    required this.photoCount,
    this.onRetry,
    this.error,
  });
  final WorkUploadState state;
  final int photoCount;
  final VoidCallback? onRetry;
  final String? error;
  String _bytes(int value) =>
      '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final s = WorkStrings.of(context);
    final phase = state.phase;
    final title = switch (phase) {
      WorkUploadPhase.local => s.text(
        'Saved on this device',
        'Salvat pe acest dispozitiv',
      ),
      WorkUploadPhase.preparing => s.text(
        'Preparing upload…',
        'Se pregătește încărcarea…',
      ),
      WorkUploadPhase.sending => s.text(
        'Uploading photos…',
        'Se încarcă fotografiile…',
      ),
      WorkUploadPhase.confirming =>
      state.serverConfirmed
          ? s.text(
        'Server confirmed. Updating local draft…',
        'Serverul a confirmat. Se actualizează ciorna locală…',
      )
          : s.text(
        'Sent. Waiting for server confirmation…',
        'Trimis. Se așteaptă confirmarea serverului…',
      ),
      WorkUploadPhase.waiting => s.text(
        'Waiting to retry automatically',
        'Se așteaptă reîncercarea automată',
      ),
      WorkUploadPhase.failed =>
      state.serverConfirmed
          ? s.text(
        'Uploaded. Retry local cleanup.',
        'Încărcat. Reîncearcă finalizarea locală.',
      )
          : s.text('Upload needs attention', 'Încărcarea necesită atenție'),
      WorkUploadPhase.uploaded => s.text(
        'Uploaded and confirmed',
        'Încărcat și confirmat',
      ),
    };
    final retry =
        phase == WorkUploadPhase.waiting || phase == WorkUploadPhase.failed;
    return Card(
      key: const ValueKey('workUploadPanel'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              key: const ValueKey('workUploadStatus'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              '${s.text('Photos', 'Fotografii')}: $photoCount${state.attempt == 0 ? '' : ' · ${s.text('Attempt', 'Încercare')}: ${state.attempt}'}',
            ),
            if (phase == WorkUploadPhase.sending ||
                phase == WorkUploadPhase.confirming) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: state.fraction),
              Text(
                state.total <= 0
                    ? s.text('Sending data…', 'Se trimit datele…')
                    : '${state.percent}% · ${_bytes(state.sent)} / ${_bytes(state.total)}',
              ),
            ],
            if (retry && error != null && !state.serverConfirmed) ...[
              const SizedBox(height: 6),
              Text(s.error(error)),
            ],
            if (retry && onRetry != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('retryWorkUploadNow'),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(s.text('Retry now', 'Reîncearcă acum')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}