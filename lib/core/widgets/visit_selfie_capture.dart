import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../services/linux_selfie_stub.dart'
    if (dart.library.io) '../services/linux_selfie_io.dart';
import '../services/visit_verification_service.dart';

Future<Uint8List?> captureVisitSelfie(
  BuildContext context,
  VisitVerificationService service,
) async {
  // Respect injected test/custom adapters directly.
  if (service.hasCustomSelfieAdapter) {
    return service.captureLiveSelfie();
  }

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
    return showDialog<Uint8List>(
      context: context,
      builder: (_) => const _CameraDialog(),
    );
  }

  if (kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    final result = await Navigator.of(context, rootNavigator: true).push<
        _SelfieCaptureResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _LiveSelfieCameraPage(),
      ),
    );
    if (result == null) return null;
    if (result.fallbackToSystemCamera) {
      return service.captureLiveSelfie();
    }
    return result.bytes;
  }

  return service.captureLiveSelfie();
}

class _SelfieCaptureResult {
  const _SelfieCaptureResult.bytes(this.bytes)
      : fallbackToSystemCamera = false;
  const _SelfieCaptureResult.fallback()
      : bytes = null,
        fallbackToSystemCamera = true;

  final Uint8List? bytes;
  final bool fallbackToSystemCamera;
}

class _LiveSelfieCameraPage extends StatefulWidget {
  const _LiveSelfieCameraPage();

  @override
  State<_LiveSelfieCameraPage> createState() => _LiveSelfieCameraPageState();
}

class _LiveSelfieCameraPageState extends State<_LiveSelfieCameraPage>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = true;
  bool _capturing = false;
  bool _disposing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On Web, browser permission prompts trigger brief inactive focus events;
    // releasing the stream would cancel the active getUserMedia session.
    if (kIsWeb || _disposing) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_releaseController());
    } else if (state == AppLifecycleState.resumed &&
        _controller == null &&
        !_initializing &&
        !_capturing) {
      unawaited(_initCamera());
    }
  }

  Future<void> _releaseController() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    _controller = null;
    try {
      await ctrl.dispose();
    } catch (_) {}
  }

  Future<void> _initCamera() async {
    if (!mounted || _disposing) return;
    setState(() {
      _initializing = true;
      _error = null;
    });

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _initializing = false;
            _error = 'No camera available on this device.';
          });
        }
        return;
      }

      final front = cameras.where(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      final selected = front.isNotEmpty ? front.first : cameras.first;

      final controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: kIsWeb ? null : ImageFormatGroup.jpeg,
      );

      await controller.initialize();
      if (!mounted || _disposing) {
        try {
          await controller.dispose();
        } catch (_) {}
        return;
      }

      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } on CameraException catch (e) {
      if (!mounted || _disposing) return;
      final isDenied = e.code.toLowerCase().contains('access') ||
          e.code.toLowerCase().contains('permission');
      setState(() {
        _initializing = false;
        _error = isDenied
            ? (kIsWeb
                  ? 'Camera permission denied. Allow camera access in your browser address bar, then tap Retry.'
                  : 'Camera permission denied. Allow camera access in settings or use system camera.')
            : (e.description ?? 'Unable to start camera (${e.code}).');
      });
    } catch (e) {
      if (!mounted || _disposing) return;
      setState(() {
        _initializing = false;
        _error = 'Unable to open camera: $e';
      });
    }
  }

  Future<void> _capturePhoto() async {
    if (_capturing || _disposing) return;
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    setState(() {
      _capturing = true;
      _error = null;
    });

    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (!mounted || _disposing) return;
      if (bytes.isEmpty) {
        setState(() {
          _capturing = false;
          _error = 'Captured image was empty. Please try again.';
        });
        return;
      }
      Navigator.of(context).pop(_SelfieCaptureResult.bytes(bytes));
    } on CameraException catch (e) {
      if (!mounted || _disposing) return;
      setState(() {
        _capturing = false;
        _error = e.description ?? 'Capture failed (${e.code}). Try again.';
      });
    } catch (e) {
      if (!mounted || _disposing) return;
      setState(() {
        _capturing = false;
        _error = 'Capture failed: $e';
      });
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_releaseController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final canPreview =
        !_disposing && controller != null && controller.value.isInitialized;
    final isPortrait =
        MediaQuery.orientationOf(context) == Orientation.portrait;

    double aspectRatio = kIsWeb ? 4 / 3 : 3 / 4;
    if (canPreview) {
      final rawRatio = controller.value.aspectRatio;
      if (rawRatio.isFinite && rawRatio > 0) {
        aspectRatio = !kIsWeb && isPortrait && rawRatio > 1
            ? (1 / rawRatio)
            : rawRatio;
      }
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(LucideIcons.x),
          onPressed: _capturing ? null : () => Navigator.of(context).pop(),
        ),
        title: const Text('Live Visit Selfie'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _initializing
                    ? const CircularProgressIndicator(color: Colors.white)
                    : !canPreview
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.cameraOff,
                                  color: Colors.white70,
                                  size: 44,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _error ?? 'Camera unavailable.',
                                  style: const TextStyle(color: Colors.white),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 16),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _initCamera,
                                      icon: const Icon(LucideIcons.refreshCw,
                                          size: 16),
                                      label: const Text('Retry'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                          color: Colors.white54,
                                        ),
                                      ),
                                    ),
                                    FilledButton.icon(
                                      onPressed: () => Navigator.of(context)
                                          .pop(const _SelfieCaptureResult.fallback()),
                                      icon: const Icon(LucideIcons.camera,
                                          size: 16),
                                      label: Text(
                                        kIsWeb
                                            ? 'Choose Photo File'
                                            : 'Use System Camera',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: AspectRatio(
                              aspectRatio: aspectRatio,
                              child: CameraPreview(controller),
                            ),
                          ),
              ),
            ),
            if (_error != null && canPreview)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap: canPreview && !_capturing ? _capturePhoto : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        color: canPreview && !_capturing
                            ? Colors.white.withValues(alpha: 0.25)
                            : Colors.white12,
                      ),
                      child: Center(
                        child: _capturing
                            ? const SizedBox(
                                width: 26,
                                height: 26,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Container(
                                width: 56,
                                height: 56,
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                              ),
                      ),
                    ),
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

class _CameraDialog extends StatefulWidget {
  const _CameraDialog();
  @override
  State<_CameraDialog> createState() => _CameraDialogState();
}

class _CameraDialogState extends State<_CameraDialog> {
  final camera = LinuxCameraPreview();
  StreamSubscription<Uint8List>? subscription;
  Uint8List? frame;
  String? error;

  @override
  void initState() {
    super.initState();
    subscription = camera.frames.listen(
      (image) {
        if (mounted) setState(() => frame = image);
      },
      onError: (Object e) {
        if (mounted) setState(() => error = e.toString());
      },
    );
    camera
        .start()
        .then((_) {
          if (!mounted) unawaited(camera.dispose());
        })
        .catchError((Object e) {
          if (mounted) {
            setState(
              () => error =
                  'Unable to open the camera. Check permissions and GStreamer.',
            );
          }
        });
  }

  @override
  void dispose() {
    unawaited(subscription?.cancel());
    unawaited(camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Live camera'),
    content: SizedBox(
      width: 640,
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: frame != null
            ? Image.memory(frame!, fit: BoxFit.contain, gaplessPlayback: true)
            : Center(
                child: error == null
                    ? const CircularProgressIndicator()
                    : Text(error!),
              ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: frame == null ? null : () => Navigator.pop(context, frame),
        child: const Text('Capture'),
      ),
    ],
  );
}
