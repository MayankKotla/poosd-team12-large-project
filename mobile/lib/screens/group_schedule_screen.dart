import 'dart:async';

import 'package:flutter/material.dart';

import '../models/group.dart';
import '../models/shift.dart';
import '../routes/routes.dart';
import '../utils/api_client.dart';
import '../utils/formatters.dart';
import '../utils/shift_service.dart';
import 'assign_shift_screen.dart';

/// Every shift in a group, with a title search and a weekday filter.
/// Admins can edit or delete each shift.
class GroupScheduleScreen extends StatefulWidget {
  final Group group;
  final List<GroupMemberInfo> members;

  const GroupScheduleScreen({
    super.key,
    required this.group,
    required this.members,
  });

  @override
  State<GroupScheduleScreen> createState() => _GroupScheduleScreenState();
}

class _GroupScheduleScreenState extends State<GroupScheduleScreen> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  String? _day;
  List<Shift> _shifts = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _loading = true);
    try {
      final shifts = await ShiftService.searchGroupShifts(
        groupId: widget.group.id,
        query: _searchController.text,
        day: _day,
      );
      if (!mounted) return;
      setState(() {
        _shifts = shifts;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        Routes.goToLogin(context);
        return;
      }
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  String _ownerName(Shift s) {
    if (s.ownerName != null) return s.ownerName!;
    for (final m in widget.members) {
      if (m.userId == s.userId) return m.name;
    }
    return 'Unknown user';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _edit(Shift shift) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => AssignShiftScreen(
          group: widget.group,
          members: widget.members,
          existing: shift,
        ),
      ),
    );
    if (message == null || !mounted) return;
    _showMessage(message);
    await _load(showSpinner: false);
  }

  Future<void> _delete(Shift shift) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete shift?'),
        content: Text(
          '${_ownerName(shift)}: ${shift.dayOfWeek}, '
          '${formatRange(shift.startTime, shift.endTime)}. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await ShiftService.deleteShift(shift.id);
      if (!mounted) return;
      _showMessage('Shift deleted.');
      await _load(showSpinner: false);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        Routes.goToLogin(context);
        return;
      }
      _showMessage(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.group.name} Schedule')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search by shift title',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: const Text('All days'),
                      selected: _day == null,
                      onSelected: (_) {
                        setState(() => _day = null);
                        _load();
                      },
                    ),
                  ),
                  for (final d in weekdayNames)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(d.substring(0, 3)),
                        selected: _day == d,
                        onSelected: (_) {
                          setState(() => _day = _day == d ? null : d);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: _buildList()),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(showSpinner: false),
      child: _shifts.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 80),
                Center(child: Text('No shifts match.')),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              itemCount: _shifts.length,
              itemBuilder: (context, i) {
                final s = _shifts[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${s.dayOfWeek}, ${formatRange(s.startTime, s.endTime)}',
                    ),
                    subtitle: Text(
                      '${_ownerName(s)} · ${s.title}'
                      '${s.status == ShiftStatus.offered ? ' · Offered' : ''}',
                    ),
                    trailing: widget.group.isAdmin
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit shift',
                                icon: const Icon(Icons.edit),
                                onPressed: () => _edit(s),
                              ),
                              IconButton(
                                tooltip: 'Delete shift',
                                icon: const Icon(Icons.delete),
                                onPressed: () => _delete(s),
                              ),
                            ],
                          )
                        : null,
                  ),
                );
              },
            ),
    );
  }
}
