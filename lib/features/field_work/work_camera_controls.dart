import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/control_safe_area.dart';
import '../capture/camera_controls_controller.dart';
import '../capture/camera_controls_strings.dart';
import '../capture/gps_controller.dart';
import '../capture/gps_status_panel.dart';
import 'work_strings.dart';

/// GPS is information here: it never hides or disables the shutter.
class WorkCameraControls extends StatelessWidget {
  const WorkCameraControls({
    super.key,
    required this.title,
    required this.gps,
    required this.onBack,
    required this.onTake,
    required this.onRefreshGps,
    required this.onSettings,
    required this.onRetryCamera,
    this.camera,
    this.ready = false,
    this.taking = false,
    this.loading = false,
    this.waitingForGps = false,
    this.cameraError,
  });

  final String title;
  final GpsController gps;
  final CameraControlsController? camera;
  final VoidCallback onBack, onTake, onRefreshGps, onSettings, onRetryCamera;
  final bool ready, taking, loading, waitingForGps;
  final String? cameraError;

  IconData _flashIcon(FlashMode mode) => switch (mode) {
    FlashMode.off => Icons.flash_off,
    FlashMode.auto => Icons.flash_auto,
    FlashMode.always => Icons.flash_on,
    FlashMode.torch => Icons.flashlight_on,
  };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([gps, if (camera != null) camera!]),
    builder: (context, _) {
      final s = WorkStrings.of(context);
      final cameraStrings = CameraControlsStrings.of(context);
      final enabled = ready && !taking && camera?.busy != true;
      final status = GpsStatusPanel(
        gps: gps,
        compact: true,
        enabled: !taking,
        onRefresh: onRefreshGps,
        onSettings: onSettings,
      );
      final back = IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: taking ? null : onBack,
        color: Colors.white,
        icon: const Icon(Icons.arrow_back),
      );
      final heading = Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 18),
      );
      final choices =
      camera == null
          ? <double>[]
          : <double>{camera!.minZoom, 1, 2, 3, 5, camera!.maxZoom}
          .where(
            (x) => x >= camera!.minZoom && x <= camera!.maxZoom,
      )
          .toList()
        ..sort();
      return ControlSafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final landscape =
                constraints.maxHeight < 380 && constraints.maxWidth >= 500;
            return Column(
              children: [
                if (landscape)
                  SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        back,
                        Expanded(child: heading),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: status),
                      ],
                    ),
                  )
                else ...[
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        back,
                        Expanded(child: heading),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  status,
                ],
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (loading)
                            const CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          if (cameraError != null)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  children: [
                                    Text(cameraError!),
                                    TextButton(
                                      onPressed: taking ? null : onRetryCamera,
                                      child: Text(
                                        s.text(
                                          'Retry camera',
                                          'Reîncearcă camera',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (waitingForGps)
                            Card(
                              key: const ValueKey('cameraGpsHint'),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  GpsStrings.of(context).captureHint(gps),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 100,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 18,
                        child: Text(
                          s.text(
                            'Pinch to zoom · Tap to focus',
                            'Apropie pentru zoom · Atinge pentru focalizare',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 64,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 48,
                              child: PopupMenuButton<FlashMode>(
                                key: const ValueKey('cameraFlashMenu'),
                                tooltip: cameraStrings.flash(
                                  camera?.flashMode ?? FlashMode.off,
                                ),
                                enabled:
                                enabled && camera?.flashAvailable == true,
                                iconColor: Colors.white,
                                icon: Icon(
                                  _flashIcon(
                                    camera?.flashMode ?? FlashMode.off,
                                  ),
                                ),
                                onSelected: (mode) =>
                                    unawaited(camera!.setFlash(mode)),
                                itemBuilder: (_) => [
                                  for (final mode in FlashMode.values)
                                    CheckedPopupMenuItem(
                                      key: ValueKey('cameraFlash:${mode.name}'),
                                      value: mode,
                                      checked: camera?.flashMode == mode,
                                      child: Text(cameraStrings.flash(mode)),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SizedBox(
                                height: 64,
                                child: FilledButton(
                                  key: const ValueKey('workShutter'),
                                  onPressed: enabled ? onTake : null,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: Colors.black,
                                    disabledBackgroundColor: Colors.white70,
                                    disabledForegroundColor: Colors.black54,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.camera_alt, size: 26),
                                      Text(
                                        s.text('Take photo', 'Fotografiază'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 64,
                              child: PopupMenuButton<double>(
                                key: const ValueKey('cameraZoomMenu'),
                                tooltip: cameraStrings.zoom,
                                enabled:
                                enabled && camera?.zoomAvailable == true,
                                onSelected: (value) =>
                                    unawaited(camera!.setZoom(value)),
                                itemBuilder: (_) => [
                                  for (final value in choices)
                                    PopupMenuItem(
                                      value: value,
                                      child: Text(
                                        '${value.toStringAsFixed(1)}×',
                                      ),
                                    ),
                                ],
                                child: Center(
                                  child: Text(
                                    '${(camera?.zoom ?? 1).toStringAsFixed(1)}×',
                                    key: const ValueKey('cameraZoomValue'),
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 14,
                        child: camera?.error == null
                            ? null
                            : Text(
                          cameraStrings.error(camera!.error!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      );
    },
  );
}