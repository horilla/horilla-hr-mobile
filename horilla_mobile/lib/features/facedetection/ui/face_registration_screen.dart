/// Registering your face: where you stand, and the next step the server allows.
///
/// What is offered depends on the company's policy, all read from the server:
/// register straight away, scan and then let a manager verify on this phone
/// (by password or by their own face, as the company allows), or send a request
/// and wait for approval. The app never decides who may register -- the server
/// keeps a scan out of use until it is authorized.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_inset_field.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/toast.dart';
import '../data/face_models.dart';
import '../data/facedetection_api.dart';

class FaceRegistrationScreen extends ConsumerStatefulWidget {
  const FaceRegistrationScreen({super.key});

  @override
  ConsumerState<FaceRegistrationScreen> createState() =>
      _FaceRegistrationScreenState();
}

class _FaceRegistrationScreenState
    extends ConsumerState<FaceRegistrationScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on FaceRefusal catch (refusal) {
      // The company's rules changed under this screen: show what is allowed now.
      if (refusal.code == 'authorization_required') {
        ref.invalidate(faceStatusProvider);
      }
      if (mounted) setState(() => _error = refusal.message);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _capture() async {
    final frames = await context.push<FaceFrames>(
      '/me/face-registration/capture',
    );
    if (frames == null || !mounted) return;
    int? held;
    await _guard(() async {
      final status = await ref.read(facedetectionApiProvider).register(frames);
      held = status.pendingVerificationId;
      if (held == null) {
        ref
            .read(toastProvider.notifier)
            .show(
              status.registration == FaceRegistration.requested
                  ? 'Face Sent To Your Manager For Approval'
                  : 'Face Registered',
            );
      }
      ref.invalidate(faceStatusProvider);
    });
    // Manager-assisted: the scan is good, now a manager verifies it.
    if (held != null && mounted) await _verifyWithManager(held!);
  }

  /// A server from before scan-first verification wants the manager to sign
  /// in first. That sign-in gives a one-time grant, and the capture sends it.
  Future<void> _signInThenCapture() async {
    final choice = await showModalBottomSheet<_ManagerChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => const _ManagerSignIn(
        requestId: null,
        allowPassword: true,
        allowFace: false,
      ),
    );
    final grant = choice?.grant;
    if (grant == null || !mounted) return;
    final frames = await context.push<FaceFrames>(
      '/me/face-registration/capture',
    );
    if (frames == null || !mounted) return;
    await _guard(() async {
      await ref.read(facedetectionApiProvider).register(frames, grant: grant);
      ref.read(toastProvider.notifier).show('Face Registered');
      ref.invalidate(faceStatusProvider);
    });
  }

  /// A server from before automatic submission wants a request sent first.
  Future<void> _request() => _guard(() async {
    await ref.read(facedetectionApiProvider).requestRegistration();
    ref.read(toastProvider.notifier).show('Request Sent To Your Manager');
    ref.invalidate(faceStatusProvider);
  });

  /// After the scan: the manager (or an admin) verifies on this phone, by
  /// password or by their own face, whichever the company allows.
  Future<void> _verifyWithManager(int requestId) async {
    final status = ref.read(faceStatusProvider).value ?? FaceStatus.off;
    final choice = await showModalBottomSheet<_ManagerChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _ManagerSignIn(
        requestId: requestId,
        allowPassword: status.authorizePassword,
        allowFace: status.authorizeFace,
      ),
    );
    if (choice == null || !mounted) return;
    var done = choice.registered;
    if (!done) {
      final frames = await context.push<FaceFrames>(
        '/me/face-registration/manager-face',
        extra: choice.username,
      );
      if (frames == null || !mounted) return;
      await _guard(() async {
        final result = await ref
            .read(facedetectionApiProvider)
            .authorizeWithFace(
              username: choice.username,
              frames: frames,
              requestId: requestId,
            );
        done = result.registered;
      });
    }
    if (!mounted) return;
    if (done) ref.read(toastProvider.notifier).show('Face Registered');
    ref.invalidate(faceStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(faceStatusProvider);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(title: 'Face Registration', onBack: () => context.pop()),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.refresh(faceStatusProvider.future),
              child: ListView(
                padding: const EdgeInsets.all(AppSpace.screen),
                children: [
                  status.when(
                    data: _content,
                    loading: () => const Padding(
                      padding: EdgeInsets.all(AppSpace.x20),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (_, _) => const Text('Could Not Load Your Status.'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(FaceStatus status) {
    if (!status.enabled) {
      return const AppCard(
        child: Text('Face Detection Is Not Turned On For Your Company.'),
      );
    }
    final canStart = status.canRegister;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EyebrowLabel('Your Face'),
                    const SizedBox(height: AppSpace.x6),
                    Text(
                      status.statusLabel.isEmpty
                          ? 'Not Registered'
                          : status.statusLabel,
                      style: AppText.cardTitle,
                    ),
                  ],
                ),
              ),
              StatusChip(
                status.isRegistered ? 'Ready' : 'Action Needed',
                tone: status.isRegistered
                    ? StatusTone.success
                    : StatusTone.warning,
              ),
            ],
          ),
        ),
        if (status.bypass) ...[
          const SizedBox(height: AppSpace.x12),
          const AppCard(
            child: Text(
              'A Manager Has Turned Off Your Face Check For A Short While.',
            ),
          ),
        ],
        const SizedBox(height: AppSpace.x14),
        if (_error != null) ...[
          Text(_error!, style: AppText.body.copyWith(color: AppColors.danger)),
          const SizedBox(height: AppSpace.x12),
        ],
        ..._actions(status, canStart),
        const SizedBox(height: AppSpace.x20),
        Text(
          'Your Face Is Stored As A Secure Template On Your Company\'s '
          'Server And Is Used Only To Check Your Punches.',
          style: AppText.meta,
        ),
      ],
    );
  }

  List<Widget> _actions(FaceStatus status, bool canStart) {
    final startLabel = status.isRegistered
        ? 'Register Again'
        : 'Start Face Registration';
    final held = status.pendingVerificationId;
    if (held != null) {
      return [
        const AppCard(
          child: Text(
            'Your Face Is Scanned. A Manager Or An Admin Now Verifies It On '
            'This Phone, By Password Or By Their Own Face.',
          ),
        ),
        const SizedBox(height: AppSpace.x12),
        AppButton(
          label: 'Verify With Manager',
          onPressed: _busy ? null : () => _verifyWithManager(held),
        ),
        const SizedBox(height: AppSpace.x10),
        AppButton(
          label: 'Scan Again',
          tone: AppButtonTone.outlinedDanger,
          onPressed: _busy ? null : _capture,
        ),
      ];
    }
    if (status.authorizationRequired &&
        !status.assisted &&
        status.registration == FaceRegistration.requested) {
      // Approval request: the scan was sent by itself, nothing more to tap.
      return [
        const AppCard(
          child: Text(
            'Your Face Was Sent To Your Manager For Approval. It Is '
            'Registered As Soon As They Approve. Pull Down To Refresh.',
          ),
        ),
        if (canStart) ...[
          const SizedBox(height: AppSpace.x10),
          AppButton(
            label: 'Scan Again',
            tone: AppButtonTone.outlinedDanger,
            onPressed: _busy ? null : _capture,
          ),
        ],
      ];
    }
    if (canStart) {
      return [
        if (status.authorizationRequired && status.assisted) ...[
          const AppCard(
            child: Text(
              'Scan Your Face First. Then Your Manager Or An Admin Verifies '
              'It On This Phone To Finish.',
            ),
          ),
          const SizedBox(height: AppSpace.x12),
        ],
        if (status.authorizationRequired && !status.assisted) ...[
          const AppCard(
            child: Text(
              'Scan Your Face. It Is Sent To Your Manager Automatically For '
              'Approval.',
            ),
          ),
          const SizedBox(height: AppSpace.x12),
        ],
        AppButton(
          label: _busy ? 'Please Wait…' : startLabel,
          onPressed: _busy ? null : _capture,
        ),
      ];
    }
    if (status.authorizationRequired) {
      // An older server, where authorization comes before the scan.
      if (status.assisted) {
        return [
          const AppCard(
            child: Text(
              'Manager Authorization Required. A Manager Or An Admin Signs In '
              'On This Phone, Then You Scan Your Face.',
            ),
          ),
          const SizedBox(height: AppSpace.x12),
          AppButton(
            label: _busy ? 'Please Wait…' : 'Sign In A Manager',
            onPressed: _busy ? null : _signInThenCapture,
          ),
        ];
      }
      return [
        const AppCard(
          child: Text(
            'Manager Authorization Required. Send A Request And Your '
            'Manager Will Approve It.',
          ),
        ),
        const SizedBox(height: AppSpace.x12),
        AppButton(
          label: _busy ? 'Please Wait…' : 'Request Registration',
          onPressed: _busy ? null : _request,
        ),
      ];
    }
    return const [];
  }
}

/// What the manager did: finished the registration with a password, or just
/// gave their username to verify with their face next.
class _ManagerChoice {
  const _ManagerChoice(this.username, {this.registered = false, this.grant});

  final String username;
  final bool registered;

  /// The one-time grant an older server gives instead of finishing the registration.
  final String? grant;
}

/// The manager (or an admin) verifies the scan on the employee's phone with
/// the method the company allows. The password goes to the server once and is
/// dropped with this sheet.
class _ManagerSignIn extends ConsumerStatefulWidget {
  const _ManagerSignIn({
    required this.requestId,
    required this.allowPassword,
    required this.allowFace,
  });

  final int? requestId;
  final bool allowPassword;
  final bool allowFace;

  @override
  ConsumerState<_ManagerSignIn> createState() => _ManagerSignInState();
}

class _ManagerSignInState extends ConsumerState<_ManagerSignIn> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  late bool _byPassword = widget.allowPassword;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _username.text.trim();
    if (username.isEmpty) {
      setState(() => _error = 'Enter The Manager Username First.');
      return;
    }
    if (!_byPassword) {
      Navigator.of(context).pop(_ManagerChoice(username));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(facedetectionApiProvider)
          .authorize(
            username: username,
            password: _password.text,
            requestId: widget.requestId,
          );
      _password.clear();
      if (mounted) {
        Navigator.of(context).pop(
          _ManagerChoice(
            username,
            registered: result.registered,
            grant: result.grant,
          ),
        );
      }
    } on FaceRefusal catch (refusal) {
      if (mounted) setState(() => _error = refusal.message);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final both = widget.allowPassword && widget.allowFace;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.screen,
        AppSpace.screen,
        MediaQuery.viewInsetsOf(context).bottom + AppSpace.screen,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Manager Verification', style: AppText.cardTitle),
          const SizedBox(height: AppSpace.x6),
          Text(
            'A Manager Or An Admin Verifies This Registration With Their Own '
            'Account. The Server Checks It And Nothing Is Kept On This Phone.',
            style: AppText.meta,
          ),
          const SizedBox(height: AppSpace.x14),
          if (both) ...[
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Password')),
                    selected: _byPassword,
                    onSelected: (_) => setState(() => _byPassword = true),
                  ),
                ),
                const SizedBox(width: AppSpace.x10),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Manager Face')),
                    selected: !_byPassword,
                    onSelected: (_) => setState(() => _byPassword = false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.x14),
          ],
          AppInsetField(
            label: 'Manager Username',
            controller: _username,
            autofillHints: const [AutofillHints.username],
          ),
          if (_byPassword) ...[
            const SizedBox(height: AppSpace.x12),
            AppInsetField(
              label: 'Manager Password',
              controller: _password,
              obscureText: true,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpace.x12),
            Text(
              _error!,
              style: AppText.body.copyWith(color: AppColors.danger),
            ),
          ],
          const SizedBox(height: AppSpace.x14),
          AppButton(
            label: _busy
                ? 'Checking…'
                : _byPassword
                ? 'Verify With Password'
                : 'Continue To Face Check',
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}
