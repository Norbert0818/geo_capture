import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/widgets/control_safe_area.dart';
import '../capture/photo_draft.dart';
import 'work_models.dart';
import 'work_strings.dart';

typedef PrepareWorkCapture = Future<Uint8List?> Function(
    BuildContext context,
    PhotoDraft photo,
    );

class WorkCapturePreview extends StatefulWidget {
  const WorkCapturePreview({
    super.key,
    required this.photo,
    required this.onUse,
    required this.onRetake,
    this.prepare,
  });
  final PhotoDraft photo;
  final PrepareWorkCapture? prepare;
  final VoidCallback onUse, onRetake;
  @override
  State<WorkCapturePreview> createState() => _WorkCapturePreviewState();
}

class _WorkCapturePreviewState extends State<WorkCapturePreview> {
  Uint8List? _stamped;
  bool _working = false, _failed = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Size? _size;
  late final _offset = widget.photo.capturedAtUtc
      .toLocal()
      .timeZoneOffset
      .inMinutes;

  @override
  void initState() {
    super.initState();
    _working = widget.prepare != null;
    // Show the captured frame before geocoding, stamping or image compression.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.prepare != null) _prepare();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream != null) return;
    _stream = MemoryImage(widget.photo.originalBytes)
        .resolve(const ImageConfiguration());
    _listener = ImageStreamListener((info, synchronous) {
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      if (mounted) setState(() => _size = size);
    }, onError: (Object _, StackTrace? _) {});
    _stream!.addListener(_listener!);
  }

  Future<void> _prepare() async {
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      final bytes = await widget.prepare!(context, widget.photo);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) throw StateError('work_stamp_failed');
      setState(() => _stamped = bytes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkStrings.of(context);
    final instantText =
        '${widget.photo.location.overlayText}\n${workTimestamp(widget.photo.capturedAtUtc, _offset)}';
    return PopScope(
      canPop: !_working,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: !_working,
          title: Text(s.text('Photo captured', 'Fotografie realizată')),
        ),
        body: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final fitted = _size == null
                      ? constraints.biggest
                      : applyBoxFit(
                    BoxFit.contain,
                    _size!,
                    constraints.biggest,
                  ).destination;
                  final short = fitted.shortestSide;
                  return Center(
                    child: SizedBox(
                      width: fitted.width,
                      height: fitted.height,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          InteractiveViewer(
                            minScale: 1,
                            maxScale: 8,
                            child: Image.memory(
                              _stamped ?? widget.photo.originalBytes,
                              key: ValueKey(
                                _stamped == null
                                    ? 'instantCapturedPhoto'
                                    : 'stampedCapturedPhoto',
                              ),
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            ),
                          ),
                          if (_stamped == null)
                            Positioned(
                              left: short * .015,
                              bottom: short * .015,
                              right: short * .015,
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: Container(
                                  color: const Color(0xff141820),
                                  padding: const EdgeInsets.all(6),
                                  child: Text(
                                    instantText,
                                    key: const ValueKey('instantCaptureStamp'),
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: (short * .035).clamp(12, 24),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            SizedBox(
              height: 72,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    if (_working) ...[
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        _working
                            ? s.text(
                          'Photo captured. Adding locality, coordinates and date…',
                          'Fotografie realizată. Se adaugă localitatea, coordonatele și data…',
                        )
                            : _failed
                            ? s.text(
                          'The photo is kept on this screen. Retry preparing it or retake.',
                          'Fotografia este păstrată pe acest ecran. Reîncearcă pregătirea sau refotografiază.',
                        )
                            : s.text(
                          'Check the photo, coordinates and date.',
                          'Verifică fotografia, coordonatele și data.',
                        ),
                        key: const ValueKey('capturePreviewStatus'),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: ControlSafeArea(
          top: false,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('retakeCapturedPhoto'),
                onPressed: _working ? null : widget.onRetake,
                icon: const Icon(Icons.replay),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                label: Text(s.text('Retake', 'Refotografiază')),
              ),
              if (_failed)
                FilledButton(
                  onPressed: _working ? null : _prepare,
                  key: const ValueKey('retryCapturePreparation'),
                  child: Text(
                    s.text('Retry preparation', 'Reîncearcă pregătirea'),
                  ),
                )
              else
                FilledButton.icon(
                  key: const ValueKey('useCapturedPhoto'),
                  onPressed: _working ? null : widget.onUse,
                  icon: const Icon(Icons.check),
                  label: Text(s.text('Use photo', 'Folosește fotografia')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}