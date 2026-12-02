import 'package:flutter/material.dart';

import '../models/group.dart';
import '../models/shift.dart';
import '../routes/routes.dart';
import '../utils/api_client.dart';
import '../utils/formatters.dart';
import '../utils/shift_service.dart';

/// Admin form: pick a member, a weekday and start / end times.
/// With [existing] set it edits that shift instead (the member can't change).
/// Pops with a confirmation message when the shift was saved.
class AssignShiftScreen extends StatefulWidget {
  final Group group;
  final List<GroupMemberInfo> members;
  final Shift? existing;

  const AssignShiftScreen({
    super.key,
    required this.group,
    required this.members,
    this.existing,
  });

  @override
  State<AssignShiftScreen> createState() => _AssignShiftScreenState();
}

class _AssignShiftScreenState extends State<AssignShiftScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;

  String? _userId;
  String _day = weekdayNames.first;
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 17, minute: 0);
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;

  TimeOfDay _parse(String hhmm) {
    final parts = hhmm.split(':');
    return TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 0,
      minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
  }

  @override
  void initState() {
    super.initState();
    final s = widget.existing;
    _titleController = TextEditingController(text: s?.title ?? 'Shift');
    if (s != null) {
      _userId = s.userId;
      _day = s.dayOfWeek;
      _start = _parse(s.startTime);
      _end = _parse(s.endTime);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  /// The backend stores times as "HH:mm".
  String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime({required bool start}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_hhmm(_start) == _hhmm(_end)) {
      setState(() => _error = 'Start and end time must be different.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final title = _titleController.text.trim();

    try {
      if (_editing) {
        await ShiftService.updateShift(
          widget.existing!.id,
          dayOfWeek: _day,
          startTime: _hhmm(_start),
          endTime: _hhmm(_end),
          title: title.isEmpty ? 'Shift' : title,
        );
        if (!mounted) return;
        Navigator.of(context).pop(
          'Shift updated: $_day, ${formatRange(_hhmm(_start), _hhmm(_end))}.',
        );
        return;
      }
      final member = widget.members.firstWhere((m) => m.userId == _userId);
      await ShiftService.assignShift(
        groupId: widget.group.id,
        userId: member.userId,
        dayOfWeek: _day,
        startTime: _hhmm(_start),
        endTime: _hhmm(_end),
        title: title.isEmpty ? 'Shift' : title,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        'Shift assigned to ${member.name}: $_day, '
        '${formatRange(_hhmm(_start), _hhmm(_end))}.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        Routes.goToLogin(context);
        return;
      }
      setState(() {
        _error = e.message;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit Shift' : 'Assign Shift')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.group.name,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _userId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Member',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final m in widget.members)
                      DropdownMenuItem(value: m.userId, child: Text(m.name)),
                  ],
                  onChanged:
                      _editing ? null : (value) => setState(() => _userId = value),
                  validator: (value) =>
                      value == null ? 'Choose who works this shift' : null,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _day,
                  decoration: const InputDecoration(
                    labelText: 'Day of week',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final d in weekdayNames)
                      DropdownMenuItem(value: d, child: Text(d)),
                  ],
                  onChanged: (value) => setState(() => _day = value ?? _day),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickTime(start: true),
                        icon: const Icon(Icons.schedule),
                        label: Text('Start: ${formatClock(_hhmm(_start))}'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickTime(start: false),
                        icon: const Icon(Icons.schedule),
                        label: Text('End: ${formatClock(_hhmm(_end))}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _titleController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Title (optional)',
                    hintText: 'e.g. Opening shift',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  const SizedBox(height: 12),
                ],
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_editing ? 'Save Changes' : 'Assign Shift'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
