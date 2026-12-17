/// A live check: look at the camera, then turn your head when asked.
///
/// The screen only guides and collects. It takes two photos -- facing the
/// camera, then with the head turned -- and hands them back with the server's
/// one-time challenge. Whether they are the right person, and whether they are
/// live, is decided by the server (see facedetection_api.dart); a modified app
/// gains nothing by skipping this screen.
library;

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../data/face_models.dart';
import '../data/facedetection_api.dart';

/// Why the camera is being used.
enum FacePurpose {
  register('register', 'Register Your Face'),
  punch('punch', 'Confirm It\'s You'),
  authorize('authorize', 'Verify Manager Face');

  const FacePurpose(this.apiName, this.title);

  final String apiName;
  final String title;

  /// Photos taken: registration is straight, one side, the other side; a
  /// punch or a manager's check is straight, then one turn.
  int get poses => this == FacePurpose.register ? 3 : 2;
}

/// Whether a frame in this raw format/plane-count shape is one the
/// single-plane converter below can turn into an `InputImage`.
///
/// Pulled out of [_toInputImage] so it can be unit tested: `CameraImage` only
/// has private constructors, so a fake frame cannot be built in a test.
@visibleForTesting
bool isSupportedCameraFrame({
  required int? formatRawValue,
  required int planeCount,
  required bool isAndroid,
}) {
  final format = InputImageFormatValue.fromRawValue(formatRawValue ?? -1);
  if (format == null) return false;
  if (isAndroid && format != InputImageFormat.nv21) return false;
  if (!isAndroid && format != InputImageFormat.bgra8888) return false;
  return planeCount == 1;
}

/// What a frame asks the screen to do next.
enum LiveAction { none, captureNeutral, captureTurned, captureOther }

/// Where the face sits against the camera, as far as framing goes.
enum FaceGuide { noFace, manyFaces, tooFar, tooClose, offCenter, good }

/// Judges framing from how much of the picture the face fills (0..1 of the
/// frame width) and where its centre sits (0..1 on each axis). Pure, so it is
/// tested without a camera.
@visibleForTesting
FaceGuide faceGuide({
  required int faceCount,
  double? sizeRatio,
  double? centerX,
  double? centerY,
}) {
  if (faceCount == 0) return FaceGuide.noFace;
  if (faceCount > 1) return FaceGuide.manyFaces;
  if (sizeRatio == null || centerX == null || centerY == null) {
    return FaceGuide.noFace;
  }
  if (sizeRatio < 0.25) return FaceGuide.tooFar;
  if (sizeRatio > 0.75) return FaceGuide.tooClose;
  if ((centerX - 0.5).abs() > 0.2 || (centerY - 0.5).abs() > 0.25) {
    return FaceGuide.offCenter;
  }
  return FaceGuide.good;
}

/// The one line shown under the camera: what to fix, or what to do next.
@visibleForTesting
String liveMessage({
  required FaceGuide guide,
  required bool turning,
  bool otherSide = false,
  double? yaw,
  double straightDegrees = 12,
  double turnDegrees = 25,
}) {
  switch (guide) {
    case FaceGuide.noFace:
      return 'No Face Found. Look At The Camera.';
    case FaceGuide.manyFaces:
      return 'Only One Face Should Be In The Frame.';
    case FaceGuide.tooFar when !turning:
      return 'Move Closer.';
    case FaceGuide.tooClose when !turning:
      return 'Move Back A Little.';
    case FaceGuide.offCenter when !turning:
      return 'Center Your Face In The Oval.';
    default:
      break;
  }
  final angle = yaw?.abs() ?? 0;
  if (!turning) {
    return angle > straightDegrees
        ? 'Look Straight At The Camera.'
        : 'Looking Good. Hold Still…';
  }
  if (angle >= turnDegrees) return 'Great. Hold It There…';
  if (angle >= straightDegrees) return 'Keep Turning A Little More.';
  return otherSide
      ? 'Now Turn Your Head Slowly To The Other Side.'
      : 'Now Turn Your Head Slowly To One Side.';
}

/// The prompt sequence, isolated from the camera and the detector so it can be
/// tested without either: hold still facing the camera (a run of frames), then
/// turn the head past [turnDegrees] (a short run) -- and, with three [steps],
/// turn it again to the opposite side.
@visibleForTesting
class LiveCheck {
  LiveCheck({
    this.steps = 2,
    this.straightFrames = 5,
    this.turnFrames = 2,
    this.straightDegrees = 12,
    this.turnDegrees = 25,
  });

  /// Photos in the whole check: 2 (straight, turned) or 3 (straight, then each side).
  final int steps;
  final int straightFrames;
  final int turnFrames;
  final double straightDegrees;
  final double turnDegrees;

  int _stage = 1;
  int _run = 0;
  double _firstSide = 0;

  /// The head angle when the straight photo was taken; turns are measured from it.
  double _baseYaw = 0;

  /// [yaw] as the prompts see it: as it is while facing the camera, then how
  /// far it has moved from the straight photo.
  double? relative(double? yaw) =>
      yaw == null ? null : (_stage == 1 ? yaw : yaw - _baseYaw);

  /// True once the first photo has been taken and a head turn is asked for.
  bool get turning => _stage >= 2;

  /// True while the turn to the side opposite the first is asked for.
  bool get otherSide => _stage >= 3;

  /// 1 facing the camera, 2 the first turn, 3 the opposite turn.
  int get step => _stage;

  /// How far the current step's hold has got, 0..1.
  double get progress {
    final needed = _stage == 1 ? straightFrames : turnFrames;
    return (_run / needed).clamp(0.0, 1.0);
  }

  /// How far the whole check has got, 0..1.
  double get overall => ((_stage - 1) + progress) / steps;

  /// The first photo was taken (at head angle [yaw], if known): move on to the
  /// head turn.
  void neutralTaken([double? yaw]) {
    _stage = 2;
    _run = 0;
    _baseYaw = yaw ?? 0;
  }

  /// The first turn was photographed (3-step checks): ask for the other side.
  /// [yaw] is the head's angle then, if it is known.
  void turnTaken([double? yaw]) {
    if (steps < 3 || _stage != 2) return;
    final moved = yaw == null ? 0.0 : yaw - _baseYaw;
    _firstSide = moved == 0 ? 0 : moved.sign;
    _stage = 3;
    _run = 0;
  }

  /// Feed one frame: how many faces were found, the head's left-right angle,
  /// and whether the face is framed well enough to take the first photo.
  LiveAction record({
    required int faceCount,
    double? yaw,
    bool positioned = true,
  }) {
    if (faceCount != 1 || yaw == null) {
      _run = 0;
      return LiveAction.none;
    }
    if (_stage == 1) {
      _run = yaw.abs() <= straightDegrees && positioned ? _run + 1 : 0;
      if (_run >= straightFrames) {
        neutralTaken(yaw);
        return LiveAction.captureNeutral;
      }
      return LiveAction.none;
    }
    final moved = yaw - _baseYaw;
    final past = moved.abs() >= turnDegrees;
    // The third pose is the opposite side to the second.
    final rightSide =
        _stage != 3 || _firstSide == 0 || moved.sign != _firstSide;
    _run = past && rightSide ? _run + 1 : 0;
    if (_run < turnFrames) return LiveAction.none;
    if (_stage == 3) return LiveAction.captureOther;
    if (steps >= 3) turnTaken(yaw);
    return LiveAction.captureTurned;
  }
}

class FaceCaptureScreen extends ConsumerStatefulWidget {
  const FaceCaptureScreen({super.key, required this.purpose, this.username});

  final FacePurpose purpose;

  /// The manager being verified, for [FacePurpose.authorize].
  final String? username;

  @override
  ConsumerState<FaceCaptureScreen> createState() => _FaceCaptureScreenState();
}

enum _Status { starting, ready, working, denied, unavailable, failed }

/// How loudly an indication is shown: all well, something to fix, or a hint.
enum _Tone { good, warn, info }

/// What the pill over the camera says, and how.
class _Indication {
  const _Indication(this.message, this.icon, this.tone);

  final String message;
  final IconData icon;
  final _Tone tone;
}

class _FaceCaptureScreenState extends ConsumerState<FaceCaptureScreen> {
  CameraController? _controller;
  FaceDetector? _detector;
  _Status _status = _Status.starting;
  late final LiveCheck _check = LiveCheck(steps: widget.purpose.poses);
  bool _processing = false;
  bool _capturing = false;
  bool _finished = false;
  String? _challenge;
  String? _error;
  Uint8List? _neutral;
  Uint8List? _turned;
  int _faceCount = 0;
  FaceGuide _guide = FaceGuide.noFace;
  double? _yaw;

  // Detector health: a camera can hand over frames the detector reads
  // sideways, so with no face ever seen the rotation is tried in turn.
  int _rotationTry = 0;
  int _emptyFrames = 0;
  int _frames = 0;
  bool _everSawFace = false;
  String? _lastError;
  DateTime? _startedAt;
  Timer? _ticker;

  // When the phone's detector throws, the server reads the frames instead.
  int _detectorFailures = 0;
  bool _useServer = false;
  int _serverRotation = 0;
  DateTime _lastProbe = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _status = _Status.unavailable;
    } else {
      _start();
    }
  }

  Future<void> _start() async {
    setState(() {
      _status = _Status.starting;
      _error = null;
    });
    try {
      final api = ref.read(facedetectionApiProvider);
      _challenge = widget.purpose == FacePurpose.authorize
          ? await api.authorizeChallenge(widget.username ?? '')
          : await api.challenge(widget.purpose.apiName);
    } on ApiFailure catch (failure) {
      _fail(failure.message);
      return;
    } on FaceRefusal catch (refusal) {
      _fail(refusal.message);
      return;
    }
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) setState(() => _status = _Status.unavailable);
        return;
      }
      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        // One plane on both platforms, which the converter below assumes.
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      _detector = FaceDetector(
        options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast),
      );
      await controller.startImageStream(_onFrame);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _startedAt = DateTime.now();
      // Re-evaluates "the detector has gone quiet" even when no frame arrives.
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      setState(() {
        _controller = controller;
        _status = _Status.ready;
      });
    } on CameraException {
      if (mounted) setState(() => _status = _Status.denied);
    } catch (_) {
      if (mounted) setState(() => _status = _Status.unavailable);
    }
  }

  void _fail(String message) {
    if (mounted) {
      setState(() {
        _status = _Status.failed;
        _error = message;
      });
    }
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_processing || _capturing || _finished) return;
    _processing = true;
    try {
      final controller = _controller;
      if (controller == null) return;
      _frames++;
      if (_useServer) {
        await _readWithServer(image, controller);
      } else {
        await _readOnDevice(image, controller);
      }
    } catch (error) {
      // A dropped frame is not worth stopping for, but the last reason is
      // kept so it can be shown if the detector never answers.
      _lastError = error.toString();
      if (!_useServer &&
          defaultTargetPlatform == TargetPlatform.android &&
          ++_detectorFailures >= 3) {
        _useServer = true;
      }
    } finally {
      _processing = false;
    }
  }

  Future<void> _readOnDevice(
    CameraImage image,
    CameraController controller,
  ) async {
    final detector = _detector;
    if (detector == null) return;
    final rotation = _rotationDegrees(controller.description);
    final input = _toInputImage(image, rotation);
    if (input == null) {
      _lastError = 'Unsupported Camera Frame Format';
      return;
    }
    final faces = await detector.processImage(input);
    if (_capturing || _finished) return;
    _lastError = null;
    _detectorFailures = 0;
    if (faces.isNotEmpty) {
      _everSawFace = true;
      _emptyFrames = 0;
    } else if (!_everSawFace && ++_emptyFrames >= 8) {
      // Nothing found yet: the frames may be turned, so try the next way up.
      _emptyFrames = 0;
      _rotationTry = (_rotationTry + 1) % 4;
    }
    final face = faces.length == 1 ? faces.first : null;
    final upright = _uprightSize(image, rotation);
    final box = face?.boundingBox;
    await _apply(
      controller,
      faces: faces.length,
      sizeRatio: box == null ? null : box.width / upright.width,
      centerX: box == null ? null : box.center.dx / upright.width,
      centerY: box == null ? null : box.center.dy / upright.height,
      yaw: face?.headEulerAngleY,
    );
  }

  /// The phone's detector failed, so send a small grey copy of the frame to
  /// the server and use its answer. A few frames a second is plenty.
  Future<void> _readWithServer(
    CameraImage image,
    CameraController controller,
  ) async {
    final now = DateTime.now();
    if (now.difference(_lastProbe) < const Duration(milliseconds: 250)) return;
    _lastProbe = now;
    final small = _downsampleGray(image);
    if (small == null) {
      _lastError = 'Unsupported Camera Frame Format';
      return;
    }
    final found = await ref
        .read(facedetectionApiProvider)
        .probe(
          small.bytes,
          width: small.width,
          height: small.height,
          rotation:
              (controller.description.sensorOrientation + _serverRotation) %
              360,
        );
    if (_capturing || _finished) return;
    _lastError = null;
    if (found.faces > 0) {
      _everSawFace = true;
      // The server turned the frame until it found a face; keep that turn.
      _serverRotation =
          (found.rotation - controller.description.sensorOrientation) % 360;
    }
    await _apply(
      controller,
      faces: found.faces,
      sizeRatio: found.faces == 1 ? found.size : null,
      centerX: found.faces == 1 ? found.x : null,
      centerY: found.faces == 1 ? found.y : null,
      yaw: found.faces == 1 ? found.yaw : null,
    );
  }

  /// One frame's findings, from either detector: framing, the prompt sequence,
  /// and a photo when the sequence asks for one.
  Future<void> _apply(
    CameraController controller, {
    required int faces,
    double? sizeRatio,
    double? centerX,
    double? centerY,
    double? yaw,
  }) async {
    final guide = faceGuide(
      faceCount: faces,
      sizeRatio: sizeRatio,
      centerX: centerX,
      centerY: centerY,
    );
    final action = _check.record(
      faceCount: faces,
      yaw: yaw,
      positioned: guide == FaceGuide.good,
    );
    if (mounted) {
      setState(() {
        _faceCount = faces;
        _guide = guide;
        _yaw = yaw;
      });
    }
    if (action != LiveAction.none) _buzz();
    switch (action) {
      case LiveAction.captureNeutral:
        await _guardCapture(() => _takeNeutral(controller));
      case LiveAction.captureTurned:
        await _guardCapture(() => _takeTurned(controller));
      case LiveAction.captureOther:
        await _guardCapture(() => _takeOther(controller));
      case LiveAction.none:
        break;
    }
  }

  /// A short buzz as a photo is taken on its own, so the person knows to move
  /// on to the next pose. Skipped silently where the phone has haptics off.
  void _buzz() {
    HapticFeedback.heavyImpact().catchError((Object _) {});
  }

  /// The detector's rotation hint: the camera's own, then each quarter turn
  /// from it while no face has been found.
  int _rotationDegrees(CameraDescription camera) =>
      (camera.sensorOrientation + _rotationTry * 90) % 360;

  /// No face has been seen for a few seconds: the detector is not helping, so
  /// the button is offered on its own. The server still checks the photos.
  bool get _detectorSilent {
    final started = _startedAt;
    return !_everSawFace &&
        started != null &&
        DateTime.now().difference(started) > const Duration(seconds: 5);
  }

  /// Runs one capture at a time, so the button and the automatic path never
  /// both take a photo.
  Future<void> _guardCapture(Future<void> Function() job) async {
    if (_capturing || _finished) return;
    _capturing = true;
    try {
      await job();
    } catch (_) {
      // The camera was busy; the next try (or the button) takes the photo.
    } finally {
      _capturing = false;
    }
  }

  /// The button: take the photo for the current step by hand.
  Future<void> _captureByHand() async {
    final controller = _controller;
    if (controller == null) return;
    await _guardCapture(() async {
      switch (_check.step) {
        case 1:
          _check.neutralTaken(_yaw);
          await _takeNeutral(controller);
        case 2:
          _check.turnTaken(_yaw);
          await _takeTurned(controller);
        default:
          await _takeOther(controller);
      }
    });
  }

  Future<Uint8List> _shoot(CameraController controller) async {
    if (controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
    final file = await controller.takePicture();
    return file.readAsBytes();
  }

  Future<void> _takeNeutral(CameraController controller) async {
    _neutral = await _shoot(controller);
    if (!mounted) return;
    setState(() {});
    await controller.startImageStream(_onFrame);
  }

  /// The first head turn. A two-photo check is done after it; a three-photo
  /// check carries on to the other side.
  Future<void> _takeTurned(CameraController controller) async {
    if (_neutral == null || _challenge == null) return;
    if (widget.purpose.poses >= 3) {
      _turned = await _shoot(controller);
      if (!mounted) return;
      setState(() {});
      await controller.startImageStream(_onFrame);
      return;
    }
    _finished = true;
    final turned = await _shoot(controller);
    _done(turned: turned);
  }

  Future<void> _takeOther(CameraController controller) async {
    if (_neutral == null || _turned == null || _challenge == null) return;
    _finished = true;
    final other = await _shoot(controller);
    _done(turned: _turned!, other: other);
  }

  void _done({required Uint8List turned, Uint8List? other}) {
    if (!mounted) return;
    setState(() => _status = _Status.working);
    context.pop(
      FaceFrames(
        neutral: _neutral!,
        turned: turned,
        turnedOther: other,
        challenge: _challenge!,
      ),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _detector?.close();
    final controller = _controller;
    if (controller != null) {
      if (controller.value.isStreamingImages) controller.stopImageStream();
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: SafeArea(
        child: Column(
          children: [
            AppTopBar(
              title: widget.purpose.title,
              onDark: true,
              onBack: () => context.pop(),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    switch (_status) {
      case _Status.starting:
      case _Status.working:
        return const Center(
          child: CircularProgressIndicator(color: AppColors.surface),
        );
      case _Status.ready:
        return _live();
      case _Status.denied:
        return _message(
          'Camera Access Is Off For Horilla HR. Turn It On In Settings To Continue.',
        );
      case _Status.unavailable:
        return _message(
          kIsWeb
              ? 'Face Checks Need The Mobile App.'
              : 'No Usable Camera Was Found On This Device.',
        );
      case _Status.failed:
        return _message(
          _error ?? 'The Face Check Could Not Start.',
          retry: true,
        );
    }
  }

  /// The pill's words, icon and tone for the frame just read.
  _Indication _indication({required bool silent}) {
    if (silent) {
      return const _Indication(
        'The Face Scan Is Not Responding. Take The Photos By Hand.',
        Icons.touch_app_outlined,
        _Tone.warn,
      );
    }
    final turning = _check.turning;
    final message = liveMessage(
      guide: _guide,
      turning: turning,
      otherSide: _check.otherSide,
      yaw: _check.relative(_yaw),
      straightDegrees: _check.straightDegrees,
      turnDegrees: _check.turnDegrees,
    );
    switch (_guide) {
      case FaceGuide.noFace:
        return _Indication(message, Icons.search_rounded, _Tone.warn);
      case FaceGuide.manyFaces:
        return _Indication(message, Icons.groups_outlined, _Tone.warn);
      case FaceGuide.tooFar when !turning:
        return _Indication(message, Icons.zoom_in_rounded, _Tone.warn);
      case FaceGuide.tooClose when !turning:
        return _Indication(message, Icons.zoom_out_rounded, _Tone.warn);
      case FaceGuide.offCenter when !turning:
        return _Indication(
          message,
          Icons.center_focus_strong_outlined,
          _Tone.warn,
        );
      default:
        break;
    }
    final moved = _check.relative(_yaw)?.abs() ?? 0;
    if (!turning) {
      return moved > _check.straightDegrees
          ? _Indication(message, Icons.face_outlined, _Tone.info)
          : _Indication(message, Icons.check_circle_rounded, _Tone.good);
    }
    return moved >= _check.turnDegrees
        ? _Indication(message, Icons.check_circle_rounded, _Tone.good)
        : _Indication(message, Icons.swap_horiz_rounded, _Tone.info);
  }

  Widget _live() {
    final controller = _controller!;
    final turning = _check.turning;
    final silent = _detectorSilent;
    final indication = _indication(silent: silent);
    final overall = _check.overall;
    final steps = _check.steps;
    final previewSize = controller.value.previewSize;
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.x20,
              AppSpace.x6,
              AppSpace.x20,
              AppSpace.x12,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.card),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Cover-fit, so the preview is never stretched.
                  if (previewSize == null)
                    CameraPreview(controller)
                  else
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: previewSize.height,
                        height: previewSize.width,
                        child: CameraPreview(controller),
                      ),
                    ),
                  CustomPaint(
                    painter: _OvalGuidePainter(
                      color: switch (indication.tone) {
                        _Tone.good => AppColors.successDot,
                        _Tone.warn => const Color(0xFFF2B84B),
                        _Tone.info => AppColors.surface,
                      },
                    ),
                  ),
                  if (turning)
                    const Align(
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(left: AppSpace.x12),
                            child: Icon(
                              Icons.arrow_back_rounded,
                              color: AppColors.surface,
                              size: 36,
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(right: AppSpace.x12),
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              color: AppColors.surface,
                              size: 36,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpace.x12),
                      child: _StatusPill(indication: indication),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.x20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'Step ${_check.step} Of $steps · '
                    '${!turning
                        ? 'Look Straight'
                        : _check.otherSide
                        ? 'Turn To The Other Side'
                        : 'Turn Your Head'}',
                    style: AppText.meta.copyWith(color: AppColors.onDark2),
                  ),
                  const Spacer(),
                  Text(
                    '${(overall * 100).round()}%',
                    style: AppText.meta.copyWith(color: AppColors.onDark2),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.x6),
              _StepBar(steps: steps, overall: overall),
              const SizedBox(height: AppSpace.x12),
              if (silent) ...[
                Text(
                  'Scan Details: $_frames Frames, '
                  '${_useServer ? 'Server Scan, ' : ''}'
                  '${_lastError ?? 'No Face Found'}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.meta.copyWith(color: AppColors.ink4),
                ),
                const SizedBox(height: AppSpace.x8),
              ],
              _Reference(step: _check.step, steps: steps),
              const SizedBox(height: AppSpace.x12),
              AppButton(
                label: !turning
                    ? 'Capture Photo'
                    : _check.otherSide
                    ? 'Capture Other Side'
                    : 'Capture Turned Photo',
                icon: Icons.camera_alt_rounded,
                onPressed: (_faceCount == 1 || silent) && !_capturing
                    ? _captureByHand
                    : null,
              ),
              const SizedBox(height: AppSpace.x8),
              Text(
                _faceCount == 1 || silent
                    ? 'Photos Are Taken Automatically When You Hold The Pose, '
                          'Or Tap To Capture Now.'
                    : 'Show Your Face To The Camera To Start.',
                textAlign: TextAlign.center,
                style: AppText.meta.copyWith(color: AppColors.onDark2),
              ),
              const SizedBox(height: AppSpace.x16),
            ],
          ),
        ),
      ],
    );
  }

  Widget _message(String text, {bool retry = false}) {
    return Padding(
      padding: const EdgeInsets.all(AppSpace.screen),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: AppColors.surface),
          ),
          if (retry) ...[
            const SizedBox(height: AppSpace.x20),
            AppButton(
              label: 'Try Again',
              tone: AppButtonTone.onDark,
              onPressed: _start,
            ),
          ],
        ],
      ),
    );
  }
}

/// The message over the camera: green when right, amber when something needs
/// fixing, dark when it is only a hint. Text is large enough to read at arm's
/// length.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.indication});

  final _Indication indication;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (indication.tone) {
      _Tone.good => (AppColors.success, AppColors.surface),
      _Tone.warn => (const Color(0xFFF2B84B), AppColors.ink),
      _Tone.info => (AppColors.ink.withValues(alpha: 0.82), AppColors.surface),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.x14,
        vertical: AppSpace.x10,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(indication.icon, size: 22, color: foreground),
          const SizedBox(width: AppSpace.x8),
          Flexible(
            child: Text(
              indication.message,
              style: AppText.body.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One segment per photo, each filling as its pose is held, so it is clear
/// how many are left.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.steps, required this.overall});

  final int steps;
  final double overall;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < steps; i++) ...[
          if (i > 0) const SizedBox(width: AppSpace.x6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (overall * steps - i).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: AppColors.ink3,
                color: AppColors.successDot,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// What the poses look like, with the current one lit and the finished ones
/// ticked, and the few things that make a check pass.
class _Reference extends StatelessWidget {
  const _Reference({required this.step, required this.steps});

  final int step;
  final int steps;

  _PoseState _state(int pose) => step == pose
      ? _PoseState.active
      : step > pose
      ? _PoseState.done
      : _PoseState.waiting;

  @override
  Widget build(BuildContext context) {
    final three = steps >= 3;
    return Container(
      padding: const EdgeInsets.all(AppSpace.x12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.ink3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _PoseTile(
                    icon: Icons.face_outlined,
                    title: 'Look Straight',
                    note: three ? '' : 'Face The Camera',
                    state: _state(1),
                  ),
                ),
                const SizedBox(width: AppSpace.x8),
                Expanded(
                  child: _PoseTile(
                    icon: three
                        ? Icons.arrow_back_rounded
                        : Icons.swap_horiz_rounded,
                    title: three ? 'Turn Left Or Right' : 'Turn Your Head',
                    note: three ? '' : 'Slowly, Either Side',
                    state: _state(2),
                  ),
                ),
                if (three) ...[
                  const SizedBox(width: AppSpace.x8),
                  Expanded(
                    child: _PoseTile(
                      icon: Icons.arrow_forward_rounded,
                      title: 'Then Turn The Other Way',
                      note: '',
                      state: _state(3),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.x10),
          Text(
            'Good Light On Your Face · No Cap, Mask Or Sunglasses · '
            'Only You In The Frame',
            textAlign: TextAlign.center,
            style: AppText.meta.copyWith(color: AppColors.onDark2),
          ),
        ],
      ),
    );
  }
}

enum _PoseState { waiting, active, done }

class _PoseTile extends StatelessWidget {
  const _PoseTile({
    required this.icon,
    required this.title,
    required this.note,
    required this.state,
  });

  final IconData icon;
  final String title;
  final String note;
  final _PoseState state;

  @override
  Widget build(BuildContext context) {
    final active = state == _PoseState.active;
    final done = state == _PoseState.done;
    final tint = done
        ? AppColors.successDot
        : active
        ? AppColors.surface
        : AppColors.ink4;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.x6,
        vertical: AppSpace.x10,
      ),
      decoration: BoxDecoration(
        color: active ? AppColors.surface.withValues(alpha: 0.08) : null,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: done
              ? AppColors.successDot
              : active
              ? AppColors.surface
              : AppColors.ink3,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(done ? Icons.check_circle : icon, color: tint, size: 30),
          const SizedBox(height: AppSpace.x6),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: AppText.meta.copyWith(
              color: tint,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
          if (note.isNotEmpty)
            Text(
              note,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: AppText.meta.copyWith(color: AppColors.ink4, height: 1.2),
            ),
        ],
      ),
    );
  }
}

/// Dims everything outside an oval and outlines it: the place to put the face.
class _OvalGuidePainter extends CustomPainter {
  const _OvalGuidePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * 0.66;
    final oval = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.56),
      width: width,
      height: width * 1.3,
    );
    final scrim = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addOval(oval),
    );
    canvas.drawPath(
      scrim,
      Paint()..color = const Color(0xFF000000).withValues(alpha: 0.45),
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_OvalGuidePainter old) => old.color != color;
}

/// The frame's size as the detector sees it: turned upright, so a phone held
/// in portrait reports width < height whatever the sensor's own layout.
Size _uprightSize(CameraImage image, int rotation) {
  final turned = rotation == 90 || rotation == 270;
  return turned
      ? Size(image.height.toDouble(), image.width.toDouble())
      : Size(image.width.toDouble(), image.height.toDouble());
}

/// `CameraImage` -> the type google_mlkit's detector takes. A multi-plane image
/// returns null and the frame is skipped rather than crashing the stream.
///
/// [rotationDegrees] starts at the camera's sensor orientation, right for a
/// phone held upright, and is turned a quarter at a time if no face is found.
InputImage? _toInputImage(CameraImage image, int rotationDegrees) {
  final supported = isSupportedCameraFrame(
    formatRawValue: image.format.raw,
    planeCount: image.planes.length,
    isAndroid: defaultTargetPlatform == TargetPlatform.android,
  );
  if (!supported) return null;
  final format = InputImageFormatValue.fromRawValue(image.format.raw)!;
  final rotation =
      InputImageRotationValue.fromRawValue(rotationDegrees) ??
      InputImageRotation.rotation0deg;
  return InputImage.fromBytes(
    bytes: image.planes.first.bytes,
    metadata: InputImageMetadata(
      size: Size(image.width.toDouble(), image.height.toDouble()),
      rotation: rotation,
      format: format,
      bytesPerRow: image.planes.first.bytesPerRow,
    ),
  );
}

/// A quarter-size grey copy of an Android NV21 frame (its brightness plane, every
/// second pixel each way), small enough to send for a quick look. Null for any
/// other frame layout.
({Uint8List bytes, int width, int height})? _downsampleGray(CameraImage image) {
  if (defaultTargetPlatform != TargetPlatform.android ||
      image.planes.length != 1) {
    return null;
  }
  final width = image.width;
  final height = image.height;
  final source = image.planes.first.bytes;
  if (source.length < width * height) return null;
  final outWidth = width ~/ 2;
  final outHeight = height ~/ 2;
  final out = Uint8List(outWidth * outHeight);
  var index = 0;
  for (var y = 0; y < outHeight; y++) {
    final row = y * 2 * width;
    for (var x = 0; x < outWidth; x++) {
      out[index++] = source[row + x * 2];
    }
  }
  return (bytes: out, width: outWidth, height: outHeight);
}
