import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'work_file_share.dart';
import 'work_repository.dart';
import 'work_strings.dart';

class WorkExcelButton extends StatefulWidget {
  const WorkExcelButton({
    super.key,
    required this.export,
    this.shareFile,
    this.kind = 'works',
    this.enabled = true,
  });
  final Future<Uint8List> Function(CancelToken token) export;
  final WorkFileShare? shareFile;
  final String kind;
  final bool enabled;
  @override
  State<WorkExcelButton> createState() => _WorkExcelButtonState();
}

class _WorkExcelButtonState extends State<WorkExcelButton> {
  CancelToken? _cancel;

  Future<void> _export() async {
    if (_cancel != null || !widget.enabled) return;
    final token = CancelToken();
    final share = widget.shareFile ?? shareWorkFile;
    final kind = widget.kind.replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_');
    final timestamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp('[^0-9]'), '')
        .substring(0, 14);
    final filename = 'geocapture_${kind}_$timestamp.xlsx';
    final s = WorkStrings.of(context);
    setState(() => _cancel = token);
    try {
      final bytes = await widget.export(token);
      if (!mounted || token.isCancelled) return;
      await share(context, bytes, filename, workExcelMimeType);
    } catch (error) {
      if (mounted && !token.isCancelled) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.error(error.toString()))));
      }
    } finally {
      if (mounted && identical(_cancel, token)) setState(() => _cancel = null);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkStrings.of(context);
    return OutlinedButton.icon(
      onPressed: widget.enabled && _cancel == null ? _export : null,
      icon: SizedBox(
        width: 24,
        height: 24,
        child: _cancel == null
            ? const Icon(Icons.table_chart_outlined, size: 24)
            : const Padding(
          padding: EdgeInsets.all(3),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      label: Text(s.text('Export Excel', 'Exportă Excel')),
    );
  }
}