import 'package:dita_app/utils/dita_toast.dart';
import 'package:dita_app/widgets/dita_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/timetable_provider.dart';
import '../services/scheduler_service.dart';

/// Native Daystar Student Portal sync screen backed by `POST /api/portal-sync/`.
/// Syncs the student's class schedule locally (and pre-caches matched exams so
/// `ExamTimetableScreen` and the home widget pick them up immediately).
class PortalImportScreen extends ConsumerStatefulWidget {
  const PortalImportScreen({super.key});

  @override
  ConsumerState<PortalImportScreen> createState() => _PortalImportScreenState();
}

class _PortalImportScreenState extends ConsumerState<PortalImportScreen> {
  static const Color _accentGold = Color(0xFFFFD700);
  static const Color _navy = Color(0xFF003366);

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _admissionController;
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _passwordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _isSyncing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final savedAdmission = ref.read(currentUserProvider)?.admissionNumber?.trim() ?? '';
    _admissionController = TextEditingController(text: savedAdmission);
  }

  @override
  void dispose() {
    _passwordController.clear();
    _passwordController.dispose();
    _admissionController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _startSync() async {
    if (_isSyncing) return;
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    final admission = _admissionController.text.trim();
    final password = _passwordController.text;

    setState(() {
      _isSyncing = true;
      _errorMessage = null;
    });

    final result = await ref.read(timetableRepositoryProvider).syncPortal(
          admissionNumber: admission,
          password: password,
        );

    if (!mounted) return;

    await result.fold(
      (failure) async {
        setState(() {
          _isSyncing = false;
          _errorMessage = failure.message;
        });
      },
      (syncData) async {
        if (syncData.classes.isEmpty) {
          if (syncData.exams.isNotEmpty) {
            await ref.read(examsProvider.notifier).setSyncedExams(syncData.exams);
          }
          if (!mounted) return;
          setState(() {
            _isSyncing = false;
            _errorMessage = syncData.codesFound.isNotEmpty
                ? 'Found ${syncData.codesFound.length} unit(s), but no class schedule rows were returned. Check your portal timetable or try again later.'
                : 'No classes were found on your student portal timetable.';
          });
          return;
        }

        final saved = await ref.read(timetableProvider.notifier).replaceTimetable(syncData.classes);
        if (!mounted) return;

        if (!saved) {
          setState(() {
            _isSyncing = false;
            _errorMessage = 'Synced from portal, but failed to save classes locally. Please try again.';
          });
          return;
        }

        if (syncData.exams.isNotEmpty) {
          await ref.read(examsProvider.notifier).setSyncedExams(syncData.exams);
        } else {
          await ref.read(timetableRepositoryProvider).cacheExams(const []);
          await SchedulerService.scheduleExamNotifications(const []);
          ref.invalidate(examsProvider);
        }

        _passwordController.clear();
        if (!mounted) return;

        final classCount = syncData.classes.length;
        final examCount = syncData.exams.length;
        final classLabel = '$classCount class${classCount == 1 ? '' : 'es'}';
        final message = examCount > 0
            ? 'Synced $classLabel and $examCount exam${examCount == 1 ? '' : 's'}.'
            : 'Synced $classLabel.';

        DitaToast.success(context, message);
        Navigator.of(context).pop(true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Pre-fill admission number if user profile finishes loading after initState
    ref.listen<AsyncValue<UserModel?>>(authProvider, (_, next) {
      next.whenData((user) {
        final adm = user?.admissionNumber?.trim() ?? '';
        if (adm.isNotEmpty && _admissionController.text.trim().isEmpty) {
          _admissionController.text = adm;
        }
      });
    });

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.primaryColor;
    final cardColor = theme.cardColor;
    final textColor = theme.textTheme.bodyLarge?.color ?? (isDark ? Colors.white : const Color(0xFF1E293B));
    final subTextColor = isDark ? Colors.grey[400]! : const Color(0xFF64748B);
    final borderColor = isDark ? Colors.white24 : const Color(0xFFCBD5E1);

    return PopScope(
      canPop: !_isSyncing,
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(
            _isSyncing ? 'Syncing…' : 'Sync from Portal',
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          backgroundColor: primaryColor,
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: 'Close',
            onPressed: _isSyncing ? null : () => Navigator.of(context).pop(),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _isSyncing
                    ? _buildLoadingView(textColor, subTextColor)
                    : _buildFormView(
                        isDark: isDark,
                        primaryColor: primaryColor,
                        cardColor: cardColor,
                        textColor: textColor,
                        subTextColor: subTextColor,
                        borderColor: borderColor,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingView(Color textColor, Color subTextColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DaystarSpinner(size: 110),
        const SizedBox(height: 24),
        Text(
          'Signing in to the portal…',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
        ),
        const SizedBox(height: 8),
        Text(
          'Fetching your registered classes and matching exams.\nThis can take up to 30 seconds.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: subTextColor, height: 1.45),
        ),
      ],
    );
  }

  Widget _buildFormView({
    required bool isDark,
    required Color primaryColor,
    required Color cardColor,
    required Color textColor,
    required Color subTextColor,
    required Color borderColor,
  }) {
    final fillColor = isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF8FAFC);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: _accentGold.withValues(alpha: isDark ? 0.18 : 0.22),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.sync_rounded,
                  size: 30,
                  color: isDark ? _accentGold : _navy,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Student Portal Sync',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: textColor),
            ),
            const SizedBox(height: 6),
            Text(
              'Sign in with your Daystar student portal details to load your classes and exams automatically.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: subTextColor, height: 1.4),
            ),
            const SizedBox(height: 24),
            Text(
              'Admission number',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textColor),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _admissionController,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              style: TextStyle(color: textColor, fontSize: 15),
              onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
              decoration: InputDecoration(
                hintText: 'e.g. 22-0001',
                hintStyle: TextStyle(color: subTextColor.withValues(alpha: 0.7)),
                prefixIcon: Icon(Icons.badge_outlined, color: subTextColor, size: 20),
                filled: true,
                fillColor: fillColor,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: isDark ? _accentGold : primaryColor, width: 1.8),
                ),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter your admission number.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            Text(
              'Portal password',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textColor),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              style: TextStyle(color: textColor, fontSize: 15),
              onFieldSubmitted: (_) => _startSync(),
              decoration: InputDecoration(
                hintText: 'Enter your portal password',
                hintStyle: TextStyle(color: subTextColor.withValues(alpha: 0.7)),
                prefixIcon: Icon(Icons.lock_outline_rounded, color: subTextColor, size: 20),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: subTextColor,
                    size: 20,
                  ),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
                filled: true,
                fillColor: fillColor,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: isDark ? _accentGold : primaryColor, width: 1.8),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Enter your portal password.';
                }
                return null;
              },
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark ? const Color(0xFF991B1B) : const Color(0xFFFECACA),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: isDark ? const Color(0xFFFECACA) : const Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _isSyncing ? null : _startSync,
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDark ? _accentGold : _navy,
                  foregroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                icon: const Icon(Icons.sync_rounded, size: 20),
                label: const Text('Start Sync'),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.verified_user_outlined, size: 14, color: subTextColor),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Your password is never stored. It is only used once to fetch your timetable.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: subTextColor),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
