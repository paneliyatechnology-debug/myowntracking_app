import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/firebase_bootstrap.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/smartmeet_logo.dart';
import '../../../data/providers/app_providers.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/rest_auth_repository.dart';
import 'login_hero.dart';
import 'login_visuals.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _companyCodeCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _loading = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final savedCode = ref
        .read(localStorageProvider)
        .readMap(AppConstants.prefUser)?['companyCode']
        ?.toString();
    if (savedCode != null && savedCode.isNotEmpty) {
      _companyCodeCtrl.text = savedCode;
    }
  }

  @override
  void dispose() {
    _companyCodeCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _errorText = null;
    });

    try {
      await ref
          .read(authRepositoryProvider)
          .signInWithEmail(
            _emailCtrl.text,
            _passwordCtrl.text,
            companyCode: _companyCodeCtrl.text.trim().toUpperCase(),
          );
    } catch (e) {
      if (mounted) setState(() => _errorText = authAccessMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _enterDemoWorkspace() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await ref.read(authRepositoryProvider).signInDemoWorkspace();
    } catch (e) {
      if (mounted) setState(() => _errorText = authAccessMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forgotPassword() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _ForgotPasswordDialog(
        initialEmail: _emailCtrl.text,
        onSendReset: (email) =>
            ref.read(authRepositoryProvider).sendPasswordReset(email),
      ),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Password reset instructions sent if the account exists.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authRepo = ref.watch(authRepositoryProvider);
    final isRest = authRepo is RestAuthRepository;
    final isFirebase = FirebaseBootstrap.isFirebaseActive;
    final supportsLiveAuth = isFirebase || isRest;
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: AppBackground(
        login: true,
        child: Stack(
          children: [
            LoginHero(wide: isWide),
            SafeArea(
              child: Align(
                alignment: isWide ? Alignment.centerRight : Alignment.topCenter,
                child: Transform.translate(
                  offset: Offset(
                    isWide ? -MediaQuery.sizeOf(context).width * .15 : 0,
                    isWide ? -72 : 0,
                  ),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      isWide
                          ? 28
                          : keyboardVisible
                          ? 16
                          : MediaQuery.sizeOf(context).height * .41,
                      20,
                      28,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: AppCard(
                        radius: isWide ? 30 : 55,
                        elevated: !isWide,
                        backgroundColor: isWide ? Colors.transparent : null,
                        borderColor: isWide ? Colors.transparent : null,
                        padding: const EdgeInsets.fromLTRB(28, 32, 28, 30),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (isWide) ...[
                                const Center(
                                  child: SmartMeetLogo(
                                    size: 68,
                                    withShadow: true,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  AppConstants.appName,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.7,
                                      ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Client Meeting, Visit & Follow-up Manager',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: AppColors.mutedSlate,
                                  ),
                                ),
                                const SizedBox(height: 28),
                              ],
                              Text(
                                'Welcome Back',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'Sign in to manage your team, visits, and follow-ups.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: AppColors.mutedSlate,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 24),
                              if (_errorText != null) ...[
                                Container(
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    color: AppColors.lightGray,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: AppColors.charcoal.withValues(
                                        alpha: 0.25,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    _errorText!,
                                    style: const TextStyle(
                                      color: AppColors.charcoal,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                              ],
                              if (supportsLiveAuth) ...[
                                AppTextField(
                                  controller: _companyCodeCtrl,
                                  label: 'Company Code *',
                                  prefixIcon: LucideIcons.building2,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  textInputAction: TextInputAction.next,
                                  onChanged: (value) {
                                    final upper = value.toUpperCase();
                                    if (upper != value) {
                                      _companyCodeCtrl.value = TextEditingValue(
                                        text: upper,
                                        selection: TextSelection.collapsed(
                                          offset: upper.length,
                                        ),
                                      );
                                    }
                                  },
                                  validator: (v) => Validators.requiredField(
                                    v,
                                    'Company code',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                AppTextField(
                                  controller: _emailCtrl,
                                  label: 'Email Address *',
                                  prefixIcon: LucideIcons.mail,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  validator: Validators.requiredEmail,
                                ),
                                const SizedBox(height: 12),
                                AppTextField(
                                  controller: _passwordCtrl,
                                  label: 'Password *',
                                  prefixIcon: LucideIcons.lock,
                                  obscureText: _obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _submit(),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePassword
                                          ? LucideIcons.eye
                                          : LucideIcons.eyeOff,
                                      size: 17,
                                    ),
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                  ),
                                  validator: (v) => v == null || v.length < 6
                                      ? 'Password must be at least 6 characters'
                                      : null,
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Checkbox(
                                      value: _rememberMe,
                                      onChanged: _loading
                                          ? null
                                          : (value) => setState(
                                              () =>
                                                  _rememberMe = value ?? false,
                                            ),
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      'Remember me',
                                      style: theme.textTheme.labelLarge,
                                    ),
                                    const Spacer(),
                                    if (!isRest)
                                      TextButton(
                                        onPressed: _loading
                                            ? null
                                            : _forgotPassword,
                                        child: const Text('Forgot Password?'),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                GradientSignInButton(
                                  loading: _loading,
                                  onPressed: _loading ? null : _submit,
                                ),
                              ],
                              if (!isRest) ...[
                                if (supportsLiveAuth)
                                  const SizedBox(height: 10),
                                AppButton(
                                  label: 'Quick Start Workspace',
                                  icon: LucideIcons.arrowRight,
                                  variant: AppButtonVariant.subtle,
                                  fullWidth: true,
                                  onPressed: _loading
                                      ? null
                                      : _enterDemoWorkspace,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({
    required this.initialEmail,
    required this.onSendReset,
  });

  final String initialEmail;
  final Future<void> Function(String email) onSendReset;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final TextEditingController _emailCtrl;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Reset Password',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await widget.onSendReset(_emailCtrl.text);
              if (context.mounted) Navigator.pop(context, true);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(e.toString())));
              }
            }
          },
          child: const Text('Send Reset Link'),
        ),
      ],
      children: [
        AppTextField(
          controller: _emailCtrl,
          label: 'Account Email',
          hint: 'name@company.com',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
        ),
      ],
    );
  }
}
