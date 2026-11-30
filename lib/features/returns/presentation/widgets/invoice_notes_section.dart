import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:uuid/uuid.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/di/injection.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../domain/models/invoice_revision.dart';
import '../../domain/repositories/invoice_revision_repository.dart';

/// Displays the effective invoice note and its correction history.
class InvoiceNotesSection extends StatefulWidget {
  const InvoiceNotesSection({
    super.key,
    required this.target,
    required this.originalNotes,
    required this.invoiceAllowsCorrection,
  });

  final InvoiceRevisionTarget target;
  final String? originalNotes;
  final bool invoiceAllowsCorrection;

  @override
  State<InvoiceNotesSection> createState() => _InvoiceNotesSectionState();
}

class _InvoiceNotesSectionState extends State<InvoiceNotesSection> {
  List<InvoiceRevision>? _history;
  bool _loading = false;
  bool _failed = false;
  bool _editing = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    if (!_hasScopedSession()) {
      setState(() {
        _history = null;
        _loading = false;
        _failed = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final history = await getIt<InvoiceRevisionRepository>().history(
        widget.target,
      );
      if (mounted && generation == _loadGeneration && _hasScopedSession()) {
        setState(() {
          _history = history;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  String? get _currentNotes => _history != null && _history!.isNotEmpty
      ? _history!.first.notesAfter
      : widget.originalNotes;

  bool _hasScopedSession() {
    if (!getIt.isRegistered<StaffAuthService>()) return false;
    try {
      final auth = getIt<StaffAuthService>();
      final session = auth.activeSession;
      final user = auth.activeUser;
      return !auth.isLocked &&
          session != null &&
          user != null &&
          user.isActive &&
          session.userId == user.id &&
          session.merchantId == widget.target.merchantId &&
          session.branchId == widget.target.branchId &&
          user.merchantId == widget.target.merchantId &&
          (user.isAllBranches || user.branchId == widget.target.branchId);
    } catch (_) {
      return false;
    }
  }

  bool _canEdit() {
    if (!widget.invoiceAllowsCorrection || !_hasScopedSession()) return false;
    final user = getIt<StaffAuthService>().activeUser;
    return user != null && (user.isOwner || user.isManager);
  }

  Future<void> _edit() async {
    if (_editing || !_canEdit() || _history == null) return;
    _editing = true;
    final sessionId = getIt<StaffAuthService>().activeSession!.id;
    final target = widget.target;
    final previousRevisionId = _history!.firstOrNull?.id;
    final notes = _currentNotes;
    try {
      final refresh = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _InvoiceNoteDialog(
          target: target,
          previousRevisionId: previousRevisionId,
          currentNotes: notes,
          canSubmit: () =>
              mounted &&
              _canEdit() &&
              getIt<StaffAuthService>().activeSession?.id == sessionId,
        ),
      );
      if (refresh == true && mounted) await _load();
    } finally {
      _editing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (getIt.isRegistered<StaffAuthCubit>()) {
      return BlocListener<StaffAuthCubit, StaffAuthState>(
        bloc: getIt<StaffAuthCubit>(),
        listener: (_, _) => _load(),
        child: _buildContent(),
      );
    }
    return _buildContent();
  }

  Widget _buildContent() {
    final current = _currentNotes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'ملاحظات الفاتورة',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
            if (_history != null && !_loading && !_failed && _canEdit())
              TextButton.icon(
                onPressed: _edit,
                icon: const Icon(AppIcons.edit, size: 18),
                label: const Text('تصحيح الملاحظة'),
              ),
          ],
        ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_failed)
          Row(
            children: [
              const Expanded(child: Text('تعذر تحميل سجل الملاحظات')),
              TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
            ],
          )
        else ...[
          Text(
            current == null || current.isEmpty ? 'لا توجد ملاحظات' : current,
          ),
          if (_history != null && _history!.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'سجل التصحيحات (${_history!.length})',
                style: const TextStyle(fontSize: 13),
              ),
              children: _history!
                  .map(
                    (revision) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        revision.creditAmountMinor != null
                            ? 'تخفيض سعر بند في الفاتورة'
                            : revision.notesAfter ?? 'تم حذف الملاحظة',
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        'السبب: ${revision.reason}\n${DateFormat('yyyy/MM/dd HH:mm').format(revision.createdAt)} • ${revision.actorId}',
                      ),
                      isThreeLine: true,
                    ),
                  )
                  .toList(),
            ),
        ],
      ],
    );
  }
}

class _InvoiceNoteDialog extends StatefulWidget {
  const _InvoiceNoteDialog({
    required this.target,
    required this.previousRevisionId,
    required this.currentNotes,
    required this.canSubmit,
  });

  final InvoiceRevisionTarget target;
  final String? previousRevisionId, currentNotes;
  final bool Function() canSubmit;

  @override
  State<_InvoiceNoteDialog> createState() => _InvoiceNoteDialogState();
}

class _InvoiceNoteDialogState extends State<_InvoiceNoteDialog> {
  late final _notes = TextEditingController(text: widget.currentNotes ?? '');
  final _reason = TextEditingController();
  InvoiceNoteCorrection? _pending;
  bool _saving = false;
  bool _showReload = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!widget.canSubmit()) {
      setState(() => _error = 'الجلسة غير متاحة أو لا تملك صلاحية التصحيح');
      return;
    }
    final text = _notes.text.trim();
    final reason = _reason.text.trim();
    if (text == (widget.currentNotes?.trim() ?? '') || reason.isEmpty) {
      setState(() => _error = 'يرجى تغيير الملاحظة وإدخال سبب التصحيح');
      return;
    }
    final notes = text.isEmpty ? null : text;
    if (_pending == null ||
        _pending!.notes != notes ||
        _pending!.reason != reason) {
      _pending = InvoiceNoteCorrection(
        id: const Uuid().v4(),
        target: widget.target,
        previousRevisionId: widget.previousRevisionId,
        notes: notes,
        reason: reason,
      );
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await getIt<InvoiceRevisionRepository>().correctNotes(_pending!);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _showReload = true;
          _error = 'تعذر حفظ التصحيح. حدّث السجل وحاول مجدداً.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
      title: const Text('تصحيح الملاحظة'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _notes,
              maxLines: 3,
              maxLength: InvoiceNoteCorrection.maxNoteLength,
              enabled: !_saving,
              decoration: const InputDecoration(
                labelText: 'الملاحظة',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              maxLines: 2,
              maxLength: InvoiceNoteCorrection.maxReasonLength,
              enabled: !_saving,
              decoration: const InputDecoration(
                labelText: 'سبب التصحيح (مطلوب)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: semantic.danger)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('تراجع'),
        ),
        if (_showReload && !_saving)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تحديث السجل'),
          ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
        ),
      ],
    ),
    );
  }
}
