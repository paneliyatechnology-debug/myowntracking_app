import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_form_dialog.dart';
import '../../../core/widgets/app_inputs.dart';
import '../../../data/models/client.dart';
import '../../../data/providers/app_providers.dart';

Future<Client?> showClientFormDialog(
  BuildContext context,
  WidgetRef ref, {
  Client? existing,
}) {
  return showDialog<Client>(
    context: context,
    builder: (_) => _ClientFormDialog(ref: ref, existing: existing),
  );
}

class _ClientFormDialog extends StatefulWidget {
  const _ClientFormDialog({required this.ref, this.existing});

  final WidgetRef ref;
  final Client? existing;

  @override
  State<_ClientFormDialog> createState() => _ClientFormDialogState();
}

class _ClientFormDialogState extends State<_ClientFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _businessCtrl;
  late final TextEditingController _mobileCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _contactCtrl;
  late final TextEditingController _notesCtrl;

  Client? _duplicateMatch;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _businessCtrl = TextEditingController(text: e?.businessName ?? '');
    _mobileCtrl = TextEditingController(text: e?.mobile ?? '');
    _emailCtrl = TextEditingController(text: e?.email ?? '');
    _addressCtrl = TextEditingController(text: e?.address ?? '');
    _cityCtrl = TextEditingController(text: e?.city ?? '');
    _contactCtrl = TextEditingController(text: e?.contactPerson ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _businessCtrl.dispose();
    _mobileCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _contactCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final uid = widget.ref.read(currentUserIdProvider) ?? '';
    final existing = widget.existing;
    final client = Client(
      id: existing?.id ?? 'cli_${const Uuid().v4().substring(0, 10)}',
      userId: existing?.userId.isNotEmpty == true ? existing!.userId : uid,
      name: _nameCtrl.text.trim(),
      businessName: _businessCtrl.text.trim(),
      mobile: _mobileCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      address: _addressCtrl.text.trim(),
      city: _cityCtrl.text.trim(),
      contactPerson: _contactCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    final res =
        await widget.ref.read(smartMeetRepositoryProvider).saveClient(client);
    if (mounted) Navigator.pop(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return AppFormDialog(
      title: existing == null ? 'Add Client' : 'Edit Client',
      formKey: _formKey,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(existing == null ? 'Save Client' : 'Update'),
        ),
      ],
      children: [
        AppTextField(
          controller: _nameCtrl,
          label: 'Client Name *',
          textInputAction: TextInputAction.next,
          validator: (v) => Validators.requiredField(v, 'Client Name'),
        ),
        AppTextField(
          controller: _businessCtrl,
          label: 'Shop / Business Name',
          textInputAction: TextInputAction.next,
        ),
        AppTextField(
          controller: _mobileCtrl,
          label: 'Mobile Number *',
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          validator: Validators.mobileNumber,
          onChanged: (val) async {
            if (existing != null) return;
            final match = await widget.ref
                .read(smartMeetControllerProvider)
                .findClientByMobile(val);
            if (mounted) setState(() => _duplicateMatch = match);
          },
        ),
        if (_duplicateMatch != null)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Existing client: ${_duplicateMatch!.name}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, _duplicateMatch),
                  child: const Text('Use Existing'),
                ),
              ],
            ),
          ),
        AppTextField(
          controller: _emailCtrl,
          label: 'Email',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          validator: Validators.optionalEmail,
        ),
        AppTextField(
          controller: _addressCtrl,
          label: 'Address',
          textInputAction: TextInputAction.next,
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 340) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppTextField(
                    controller: _cityCtrl,
                    label: 'City',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 14),
                  AppTextField(
                    controller: _contactCtrl,
                    label: 'Contact Person',
                    textInputAction: TextInputAction.next,
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _cityCtrl,
                    label: 'City',
                    textInputAction: TextInputAction.next,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    controller: _contactCtrl,
                    label: 'Contact Person',
                    textInputAction: TextInputAction.next,
                  ),
                ),
              ],
            );
          },
        ),
        AppTextField(
          controller: _notesCtrl,
          label: 'Notes',
          maxLines: 2,
        ),
      ],
    );
  }
}
