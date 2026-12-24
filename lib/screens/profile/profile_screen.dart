import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:todo_app/controllers/auth_controller.dart';
import 'package:todo_app/controllers/migration_controller.dart';
import 'package:todo_app/models/migration_models.dart';
import 'package:todo_app/models/user_profile_model.dart';
import 'package:todo_app/screens/auth/welcome_screen.dart';
import 'package:todo_app/widgets/auth_widgets.dart';
import 'package:todo_app/widgets/finance_formatters.dart';
import 'package:todo_app/widgets/migration_prompt_dialog.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();

  DateTime? _dob;
  String _country = 'India';
  String _currency = 'INR';
  String _language = 'English';
  bool _editing = false;
  String? _seededForUserId;

  AuthController get _auth => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : Get.put(AuthController());

  MigrationController get _migration => Get.isRegistered<MigrationController>()
      ? Get.find<MigrationController>()
      : Get.put(MigrationController());

  @override
  void initState() {
    super.initState();
    if (_auth.profile.value == null && _auth.isLocalOnlyMode) {
      _auth.restoreSession();
    }
    _syncFromProfile(_auth.profile.value);
    // TEMPORARILY DISABLED – LOCAL ONLY MODE
    if (!_auth.isLocalOnlyMode && _auth.session.value != null) {
      _migration.loadCheckpointForUser(_auth.session.value!.userId);
    }
  }

  void _syncFromProfile(UserProfile? p) {
    if (p == null) return;
    _nameCtrl.text = p.fullName;
    _mobileCtrl.text = p.mobileNumber;
    _dob = p.dateOfBirth;
    _country = kSupportedCountries.contains(p.country) ? p.country : 'Other';
    _currency = kSupportedCurrencies.contains(p.currency) ? p.currency : 'INR';
    _language = kSupportedLanguages.contains(p.language)
        ? p.language
        : 'English';
    _seededForUserId = p.userId;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadPhoto() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 900,
      maxHeight: 900,
      imageQuality: 85,
    );
    if (picked == null) return;

    final bytes = await picked.readAsBytes();
    final ext = picked.name.contains('.') ? picked.name.split('.').last : 'jpg';
    await _auth.uploadProfilePhoto(bytes: bytes, fileExtension: ext);
  }

  Future<void> _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final current = _auth.profile.value;
    if (current == null) return;

    final updated = current.copyWith(
      fullName: _nameCtrl.text.trim(),
      mobileNumber: _mobileCtrl.text.trim(),
      dateOfBirth: _dob,
      clearDateOfBirth: _dob == null,
      country: _country,
      currency: _currency,
      language: _language,
    );

    final ok = await _auth.updateProfile(updated);
    if (ok && mounted) {
      setState(() => _editing = false);
    }
  }

  Future<void> _showChangePasswordSheet() async {
    final formKey = GlobalKey<FormState>();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscureNew = true;
    bool obscureConfirm = true;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 8,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Change Password',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: newCtrl,
                  obscureText: obscureNew,
                  decoration: InputDecoration(
                    labelText: 'New Password *',
                    border: const OutlineInputBorder(),
                    helperText: 'Minimum 8 characters',
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setSheetState(() => obscureNew = !obscureNew),
                      icon: Icon(
                        obscureNew
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) => v == null || v.length < 8
                      ? 'Password must be at least 8 characters'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirmCtrl,
                  obscureText: obscureConfirm,
                  decoration: InputDecoration(
                    labelText: 'Confirm Password *',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setSheetState(() => obscureConfirm = !obscureConfirm),
                      icon: Icon(
                        obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) =>
                      v != newCtrl.text ? 'Passwords do not match' : null,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    final ok = await _auth.changePassword(newCtrl.text);
                    if (ok && sheetCtx.mounted) {
                      Navigator.of(sheetCtx).pop();
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: MyLedgerTheme.primaryPurple,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Update Password'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out of Due and Dough?'),
        content: const Text(
          'Your local records stay safe on this device. You can sign back in anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _auth.signOut();
      Get.offAll(() => const WelcomeScreen());
    }
  }

  Future<void> _confirmDeleteAccount() async {
    if (_auth.isLoading.value || _auth.isDeletingAccount.value) return;

    String typedConfirm = '';
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account Permanently?'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This permanently deletes your cloud profile, synced financial records, and profile photos. Type DELETE below to confirm.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                onChanged: (v) => typedConfirm = v,
                decoration: const InputDecoration(
                  labelText: 'Type DELETE to confirm',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v ?? typedConfirm).trim() == 'DELETE'
                    ? null
                    : 'Type DELETE exactly',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Delete Account'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await _auth.deleteAccount();
      if (ok && mounted) {
        Get.offAll(() => const WelcomeScreen());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    final migration = _migration;

    return Scaffold(
      backgroundColor: MyLedgerTheme.bgColor,
      appBar: AppBar(
        backgroundColor: MyLedgerTheme.bgColor,
        title: const Text('Profile & Account'),
        actions: [
          Obx(() {
            if (auth.profile.value == null) return const SizedBox.shrink();
            return IconButton(
              tooltip: _editing ? 'Cancel editing' : 'Edit profile',
              onPressed: () {
                setState(() {
                  _editing = !_editing;
                  if (!_editing) _syncFromProfile(auth.profile.value);
                });
              },
              icon: Icon(_editing ? Icons.close : Icons.edit_outlined),
            );
          }),
        ],
      ),
      body: Obx(() {
        final profile = auth.profile.value;
        final session = auth.session.value;

        if (profile == null || session == null) {
          if (auth.isLocalOnlyMode) {
            return const Center(child: CircularProgressIndicator());
          }
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.account_circle_outlined,
                      size: 58,
                      color: MyLedgerTheme.primaryPurple,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Not Signed In',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sign in or create a Due and Dough account to sync your profile and backup your records.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: MyLedgerTheme.subtitleInk),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => Get.to(() => const WelcomeScreen()),
                      style: FilledButton.styleFrom(
                        backgroundColor: MyLedgerTheme.primaryPurple,
                      ),
                      child: const Text('Sign In / Create Account'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (_seededForUserId != profile.userId && !_editing) {
          _syncFromProfile(profile);
        }

        final cp = migration.checkpoint.value;
        final summary = migration.detectLocalDataSummary();
        final localAvatarFile =
            (profile.avatarPath != null &&
                profile.avatarPath!.isNotEmpty &&
                File(profile.avatarPath!).existsSync())
            ? File(profile.avatarPath!)
            : null;
        final ImageProvider? avatarImage = localAvatarFile != null
            ? FileImage(localAvatarFile)
            : ((profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty)
                  ? NetworkImage(profile.avatarUrl!)
                  : null);

        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (auth.isLocalOnlyMode) ...[
              const AuthStatusBanner(
                message:
                    'Local-Only Personal Mode: Profile and finance records are saved locally on this device (Supabase cloud sync is temporarily disabled).',
                isError: false,
              ),
              const SizedBox(height: 12),
            ],
            if (auth.errorMessage.value != null) ...[
              AuthStatusBanner(
                message: auth.errorMessage.value!,
                isError: true,
              ),
              const SizedBox(height: 12),
            ],
            if (auth.infoMessage.value != null) ...[
              AuthStatusBanner(
                message: auth.infoMessage.value!,
                isError: false,
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: MyLedgerTheme.primaryPurple.withValues(alpha: 0.06),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 46,
                        backgroundColor: MyLedgerTheme.softLavender,
                        backgroundImage: avatarImage,
                        child: avatarImage == null
                            ? Text(
                                profile.initials,
                                style: const TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  color: MyLedgerTheme.primaryPurple,
                                ),
                              )
                            : null,
                      ),
                      Material(
                        color: MyLedgerTheme.primaryPurple,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: auth.isLoading.value
                              ? null
                              : _pickAndUploadPhoto,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(
                              Icons.camera_alt_outlined,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    profile.fullName.isEmpty
                        ? 'Due and Dough User'
                        : profile.fullName,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: MyLedgerTheme.darkPurple,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    profile.email,
                    style: const TextStyle(color: MyLedgerTheme.subtitleInk),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Personal & Preferences',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _nameCtrl,
                      enabled: _editing,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => v == null || v.trim().length < 2
                          ? 'Full name is required'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: profile.email,
                      enabled: false,
                      decoration: const InputDecoration(
                        labelText: 'Email Address',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _mobileCtrl,
                      enabled: _editing,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Mobile Number',
                        prefixIcon: Icon(Icons.phone_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: !_editing
                                ? null
                                : () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _dob ?? DateTime(1998, 1, 1),
                                      firstDate: DateTime(1920),
                                      lastDate: DateTime.now(),
                                    );
                                    if (picked != null) {
                                      setState(() => _dob = picked);
                                    }
                                  },
                            icon: const Icon(Icons.cake_outlined, size: 18),
                            label: Text(
                              _dob == null
                                  ? 'Date of Birth (Optional)'
                                  : 'DOB: ${formatShortDate(_dob!)}',
                            ),
                          ),
                        ),
                        if (_editing && _dob != null) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Clear date of birth',
                            onPressed: () => setState(() => _dob = null),
                            icon: const Icon(Icons.clear),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _country,
                      decoration: const InputDecoration(
                        labelText: 'Country',
                        prefixIcon: Icon(Icons.public_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: kSupportedCountries
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: _editing
                          ? (v) => setState(() => _country = v ?? 'India')
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _currency,
                            decoration: const InputDecoration(
                              labelText: 'Currency',
                              border: OutlineInputBorder(),
                            ),
                            items: kSupportedCurrencies
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                            onChanged: _editing
                                ? (v) => setState(() => _currency = v ?? 'INR')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _language,
                            decoration: const InputDecoration(
                              labelText: 'Language',
                              border: OutlineInputBorder(),
                            ),
                            items: kSupportedLanguages
                                .map(
                                  (l) => DropdownMenuItem(
                                    value: l,
                                    child: Text(l),
                                  ),
                                )
                                .toList(),
                            onChanged: _editing
                                ? (v) =>
                                      setState(() => _language = v ?? 'English')
                                : null,
                          ),
                        ),
                      ],
                    ),
                    if (_editing) ...[
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: auth.isLoading.value ? null : _saveProfile,
                        style: FilledButton.styleFrom(
                          backgroundColor: MyLedgerTheme.primaryPurple,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text('Save Profile Changes'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // TEMPORARILY DISABLED – LOCAL ONLY MODE
            // Cloud Backup & Migration and Security & Account (password/logout/cloud delete)
            // remain intact when a cloud AuthBackend is active.
            if (!auth.isLocalOnlyMode) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Cloud Backup & Migration',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      cp?.status == MigrationStatus.verifiedCompleted
                          ? 'Local GetStorage records (${summary.totalPrimaryRecords}) verified in cloud.'
                          : summary.hasAnyData
                          ? '${summary.totalPrimaryRecords} local records found on this device.'
                          : 'No unmigrated local records found on this device.',
                      style: const TextStyle(
                        color: MyLedgerTheme.subtitleInk,
                        fontSize: 13,
                      ),
                    ),
                    if (summary.hasAnyData &&
                        cp?.status != MigrationStatus.verifiedCompleted) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: auth.isSupabaseConfigured
                            ? () => showLocalDataMigrationDialog(
                                context,
                                userId: session.userId,
                                migrationController: migration,
                              )
                            : null,
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: Text(
                          cp?.status == MigrationStatus.failed
                              ? 'Retry Local Data Migration'
                              : 'Migrate Local Data to Cloud',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Security & Account',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_outline),
                      title: const Text('Change Password'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _showChangePasswordSheet,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.logout),
                      title: const Text('Log Out'),
                      onTap: _confirmLogout,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      enabled:
                          !auth.isLoading.value &&
                          !auth.isDeletingAccount.value,
                      leading: Icon(
                        Icons.delete_forever_outlined,
                        color: Colors.red.shade700,
                      ),
                      title: Text(
                        auth.isDeletingAccount.value
                            ? 'Deleting Account...'
                            : 'Delete Account',
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: auth.isDeletingAccount.value
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.red.shade700,
                              ),
                            )
                          : null,
                      onTap:
                          (auth.isLoading.value || auth.isDeletingAccount.value)
                          ? null
                          : _confirmDeleteAccount,
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      }),
    );
  }
}
