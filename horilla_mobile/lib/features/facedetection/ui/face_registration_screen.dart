/// Registering your face: where you stand, and the next step the server allows.
///
/// What is offered depends on the company's policy, all read from the server:
/// register straight away, ask a manager to sign in on this phone, or send a
/// request and wait for approval. The app never decides who may register -- the
/// server refuses a capture that was not authorized.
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
  /// One-time token from a manager's sign-in on this phone; lives only here.
  String? _grant;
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
    await _guard(() async {
      await ref.read(facedetectionApiProvider).register(frames, grant: _grant);
      _grant = null;
      ref.read(toastProvider.notifier).show('Face Registered');
      ref.invalidate(faceStatusProvider);
    });
  }

  Future<void> _request() => _guard(() async {
    await ref.read(facedetectionApiProvider).requestRegistration();
    ref.read(toastProvider.notifier).show('Request Sent To Your Manager');
    ref.invalidate(faceStatusProvider);
  });

  Future<void> _managerSignIn() async {
    final status = ref.read(faceStatusProvider).value ?? FaceStatus.off;
    final choice = await showModalBottomSheet<_ManagerChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _ManagerSignIn(
        allowPassword: status.authorizePassword,
        allowFace: status.authorizeFace,
      ),
    );
    if (choice == null || !mounted) return;
    var grant = choice.grant;
    if (grant == null) {
      final frames = await context.push<FaceFrames>(
        '/me/face-registration/manager-face',
        extra: choice.username,
      );
      if (frames == null || !mounted) return;
      await _guard(() async {
        grant = await ref
            .read(facedetectionApiProvider)
            .authorizeWithFace(username: choice.username, frames: frames);
      });
      if (grant == null || !mounted) return;
    }
    setState(() => _grant = grant);
    await _capture();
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
    final canStart = status.canRegister || _grant != null;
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
    if (canStart) {
      return [
        AppButton(
          label: _busy ? 'Please Wait…' : startLabel,
          onPressed: _busy ? null : _capture,
        ),
      ];
    }
    if (status.authorizationRequired) {
      if (status.assisted) {
        return [
          const AppCard(
            child: Text(
              'Manager Authorization Required. Your Manager Or An Admin '
              'Signs In Or Verifies Their Face On This Phone To Let You '
              'Register.',
            ),
          ),
          const SizedBox(height: AppSpace.x12),
          AppButton(
            label: 'Authorize With Manager',
            onPressed: _busy ? null : _managerSignIn,
          ),
        ];
      }
      if (status.registration == FaceRegistration.requested) {
        return [
          const AppCard(
            child: Text(
              'Waiting For Your Manager To Approve. Pull Down To Refresh.',
            ),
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

/// What the manager chose: a grant already obtained with a password, or just
/// their username when they will verify their face next.
class _ManagerChoice {
  const _ManagerChoice(this.username, {this.grant});

  final String username;
  final String? grant;
}

/// A manager proves who they are on the employee's phone, with a password or
/// their own face. The password goes to the server once and is dropped with
/// this sheet.
class _ManagerSignIn extends ConsumerStatefulWidget {
  const _ManagerSignIn({required this.allowPassword, required this.allowFace});

  final bool allowPassword;
  final bool allowFace;

  @override
  ConsumerState<_ManagerSignIn> createState() => _ManagerSignInState();
}

class _ManagerSignInState extends ConsumerState<_ManagerSignIn> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final grant = await ref
          .read(facedetectionApiProvider)
          .authorize(username: _username.text.trim(), password: _password.text);
      _password.clear();
      if (mounted) {
        Navigator.of(
          context,
        ).pop(_ManagerChoice(_username.text.trim(), grant: grant));
      }
    } on FaceRefusal catch (refusal) {
      if (mounted) setState(() => _error = refusal.message);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _useFace() {
    final username = _username.text.trim();
    if (username.isEmpty) {
      setState(() => _error = 'Enter The Manager Username First.');
      return;
    }
    Navigator.of(context).pop(_ManagerChoice(username));
  }

  @override
  Widget build(BuildContext context) {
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
          Text('Manager Sign-In', style: AppText.cardTitle),
          const SizedBox(height: AppSpace.x6),
          Text(
            'The Manager Proves Who They Are With Their Own Account. The '
            'Server Checks It And Nothing Is Kept On This Phone.',
            style: AppText.meta,
          ),
          const SizedBox(height: AppSpace.x14),
          AppInsetField(
            label: 'Manager Username',
            controller: _username,
            autofillHints: const [AutofillHints.username],
          ),
          const SizedBox(height: AppSpace.x12),
          if (widget.allowPassword)
            AppInsetField(
              label: 'Manager Password',
              controller: _password,
              obscureText: true,
            ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.x12),
            Text(
              _error!,
              style: AppText.body.copyWith(color: AppColors.danger),
            ),
          ],
          const SizedBox(height: AppSpace.x14),
          if (widget.allowPassword)
            AppButton(
              label: _busy ? 'Checking…' : 'Authorize With Password',
              onPressed: _busy ? null : _submit,
            ),
          if (widget.allowPassword && widget.allowFace)
            const SizedBox(height: AppSpace.x12),
          if (widget.allowFace)
            AppButton(
              label: 'Verify Manager Face',
              onPressed: _busy ? null : _useFace,
            ),
        ],
      ),
    );
  }
}
