import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_layout.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../data/providers/app_providers.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _roleCtrl = TextEditingController();
  bool _hydrated = false;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _companyCtrl.dispose();
    _roleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserStreamProvider).asData?.value;
    if (user != null && !_hydrated) {
      _hydrated = true;
      _nameCtrl.text = user.name;
      _phoneCtrl.text = user.phone;
      _companyCtrl.text = user.companyName;
      _roleCtrl.text = user.roleTitle;
    }

    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(
        child: user == null
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppLayout.formMaxWidth,
                    ),
                    child: Column(
                      children: [
                        AppCard(
                          child: Form(
                            key: _formKey,
                            child: Column(
                              children: [
                                user.photoUrl.isNotEmpty
                                    ? CircleAvatar(
                                        radius: 28,
                                        backgroundImage:
                                            NetworkImage(user.photoUrl),
                                      )
                                    : AppAvatar(
                                        name: user.name,
                                        radius: 28,
                                        isPrimary: true,
                                      ),
                                const SizedBox(height: 10),
                                Text(user.name,
                                    style: theme.textTheme.titleLarge),
                                Text(user.email,
                                    style: theme.textTheme.bodySmall),
                                const SizedBox(height: 4),
                                Text(
                                  '${user.effectiveCompanyName} · ${user.role.label}',
                                  style: theme.textTheme.labelMedium,
                                ),
                                if (user.companyCode.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () {
                                      Clipboard.setData(
                                        ClipboardData(text: user.companyCode),
                                      );
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Company Code copied'),
                                        ),
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.accentBlueSoft,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.building2,
                                            size: 13,
                                            color: AppColors.accentBlue,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              'Company Code: ${user.companyCode}',
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.accentBlue,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          const Icon(
                                            LucideIcons.copy,
                                            size: 12,
                                            color: AppColors.accentBlue,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                const Divider(height: 28),
                                AppTextField(
                                  controller: _nameCtrl,
                                  label: 'Full Name *',
                                  validator: (v) =>
                                      Validators.requiredField(v, 'Full name'),
                                ),
                                const SizedBox(height: AppLayout.fieldGap),
                                AppTextField(
                                  controller: _phoneCtrl,
                                  label: 'Mobile Number',
                                  keyboardType: TextInputType.phone,
                                ),
                                const SizedBox(height: AppLayout.fieldGap),
                                AppTextField(
                                  controller: _companyCtrl,
                                  label: 'Company',
                                  readOnly: user.companyCode.isNotEmpty,
                                ),
                                const SizedBox(height: AppLayout.fieldGap),
                                AppTextField(
                                  controller: _roleCtrl,
                                  label: 'Role',
                                  readOnly: user.companyCode.isNotEmpty,
                                ),
                                const SizedBox(height: 18),
                                AppButton(
                                  label: 'Save Changes',
                                  fullWidth: true,
                                  loading: _saving,
                                  onPressed: _saving
                                      ? null
                                      : () async {
                                          if (!_formKey.currentState!
                                              .validate()) {
                                            return;
                                          }
                                          setState(() => _saving = true);
                                          try {
                                            await ref
                                                .read(authRepositoryProvider)
                                                .updateProfile(
                                                  user.copyWith(
                                                    name:
                                                        _nameCtrl.text.trim(),
                                                    phone:
                                                        _phoneCtrl.text.trim(),
                                                    companyName: _companyCtrl
                                                        .text
                                                        .trim(),
                                                    roleTitle:
                                                        _roleCtrl.text.trim(),
                                                  ),
                                                );
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                const SnackBar(
                                                  content:
                                                      Text('Profile updated'),
                                                ),
                                              );
                                            }
                                          } finally {
                                            if (mounted) {
                                              setState(() => _saving = false);
                                            }
                                          }
                                        },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        AppButton(
                          label: 'Logout',
                          icon: LucideIcons.logOut,
                          variant: AppButtonVariant.danger,
                          fullWidth: true,
                          onPressed: () async {
                            final ok = await showConfirmDialog(
                              context,
                              title: 'Sign Out?',
                              message: 'You can sign back in anytime.',
                              confirmLabel: 'Logout',
                            );
                            if (ok) {
                              await ref.read(authRepositoryProvider).signOut();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
