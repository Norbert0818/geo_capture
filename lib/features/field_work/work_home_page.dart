import 'dart:async';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/session_user.dart';
import '../../core/widgets/control_safe_area.dart';
import 'work_editor_page.dart';
import 'work_task_page.dart';
import 'work_reports_page.dart';
import 'work_models.dart';
import 'work_photo_names.dart';
import 'work_list_filters.dart';
import 'work_list_filter_panel.dart';
import 'work_photo_view.dart';
import 'work_qr_page.dart';
import 'work_repository.dart';
import 'work_storage.dart';
import 'work_strings.dart';
import 'work_file_share.dart';
import 'work_sync_queue.dart';
import 'work_upload_panel.dart';
import 'work_upload_state.dart';
import 'work_excel_button.dart';

class FieldWorkServices {
  const FieldWorkServices({
    required this.repository,
    required this.storage,
    this.shareFile,
    this.taskServices = const WorkTaskServices(),
  });
  final WorkRepository repository;
  final SembastWorkStorage storage;
  final WorkFileShare? shareFile;
  final WorkTaskServices taskServices;
}

class WorkHomePage extends StatefulWidget {
  const WorkHomePage({super.key, required this.services, required this.user});
  final FieldWorkServices services;
  final SessionUser user;
  @override
  State<WorkHomePage> createState() => _WorkHomePageState();
}

class _WorkHomePageState extends State<WorkHomePage>
    with WidgetsBindingObserver {
  late final _store = widget.services.storage.forUser(widget.user.id);
  WorkRepository get _repository => widget.services.repository;
  late final _sync = WorkSyncQueue(store: _store, repository: _repository);
  int _syncRevision = 0;
  List<WorkDraft> _drafts = [];
  List<Map<String, dynamic>> _items = [];
  WorkSettings _settings = const WorkSettings(
    allowQrGeneration: false,
    version: '00000000-0000-0000-0000-000000000000',
  );
  bool _loading = true,
      _localReady = false,
      _all = false,
      _settingsBusy = false;
  int _page = 1, _total = 0, _loadId = 0;
  WorkListFilters _filters = const WorkListFilters();
  String? _error;
  bool _exportingCsv = false;
  CancelToken? _exportCancel;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync.addListener(_syncChanged);
    _load();
    unawaited(_sync.refresh());
  }

  @override
  void dispose() {
    _exportCancel?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _sync.removeListener(_syncChanged);
    _sync.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _sync.foreground(state == AppLifecycleState.resumed);

  void _syncChanged() {
    if (!mounted) return;
    setState(() {});
    if (_syncRevision != _sync.revision) {
      _syncRevision = _sync.revision;
      unawaited(_load());
    }
  }

  Future<void> _exportCsv(BuildContext anchor) async {
    final repository = _repository;
    if (_exportingCsv || repository is! WorkExportRepository) return;
    final s = WorkStrings.of(context);
    final cancellation = CancelToken();
    _exportCancel = cancellation;
    final all = _all;
    final filters = _filters;
    setState(() => _exportingCsv = true);
    try {
      final bytes = await (repository as WorkExportRepository).exportCsv(
        all: all,
        filters: filters,
        cancelToken: cancellation,
      );
      if (!mounted || !anchor.mounted) return;
      await (widget.services.shareFile ?? shareWorkFile)(
        anchor,
        bytes,
        workCsvFilename(DateTime.now()),
        'text/csv',
      );
    } catch (error) {
      if (mounted && !cancellation.isCancelled) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.error(error.toString()))));
      }
    } finally {
      if (identical(_exportCancel, cancellation)) _exportCancel = null;
      if (mounted) setState(() => _exportingCsv = false);
    }
  }

  bool _current(int id) => mounted && id == _loadId;

  Future<void> _load() async {
    final id = ++_loadId;
    final all = _all, number = _page, filters = _filters;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final drafts = await _store.readAll();
      if (!_current(id)) return;
      setState(() {
        _drafts = drafts;
        _localReady = true;
      });
    } catch (_) {
      if (!_current(id)) return;
      setState(() {
        _localReady = false;
        _error = 'work_local_invalid';
      });
    }
    try {
      final settings = await _repository.settings();
      if (!_current(id)) return;
      final repository = _repository;
      if (repository is! FilteredWorkRepository && !filters.isEmpty) {
        throw StateError('work_filters_unavailable');
      }
      final page = repository is FilteredWorkRepository
          ? await repository.listFiltered(
        all: all,
        page: number,
        filters: filters,
      )
          : await repository.list(all: all, page: number);
      if (!_current(id)) return;
      final total = page['total'] as int;
      final lastPage = total == 0 ? 1 : (total + 19) ~/ 20;
      if (number > lastPage) {
        setState(() => _page = lastPage);
        await _load();
        return;
      }
      setState(() {
        _settings = settings;
        _items = (page['items'] as List)
            .map((value) => Map<String, dynamic>.from(value as Map))
            .toList();
        _total = total;
      });
    } catch (failure) {
      if (_current(id) && _error == null) {
        setState(() => _error = failure.toString());
      }
    } finally {
      if (_current(id)) setState(() => _loading = false);
    }
  }

  void _applyFilters(WorkListFilters value) {
    setState(() {
      _filters = _all && widget.user.isAdmin ? value : value.withoutOwner();
      _page = 1;
      _total = 0;
      _items = [];
    });
    _load();
  }

  Future<void> _edit(WorkDraft draft) async {
    if (!_sync.reserve(draft.id)) return;
    try {
      final current = (await _store.readAll()).where(
            (value) => value.id == draft.id,
      );
      if (!mounted) return;
      if (current.isNotEmpty) {
        draft = current.first;
      } else if (draft.pendingChangeId != null) {
        await _load();
        return;
      }
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => draft.document.modern
              ? WorkTaskPage(
            draft: draft,
            store: _store,
            repository: _repository,
            allowGeneration: _settings.allowQrGeneration,
            services: widget.services.taskServices,
          )
              : WorkEditorPage(
            saveGallery: widget.services.taskServices.saveGallery,
            draft: draft,
            store: _store,
            repository: _repository,
            allowGeneration: _settings.allowQrGeneration,
          ),
        ),
      );
      if (mounted) await _load();
    } catch (failure) {
      if (mounted) setState(() => _error = failure.toString());
    } finally {
      _sync.release(draft.id);
    }
  }

  Future<void> _newWork(WorkKind kind) => _edit(
    WorkDraft(
      id: const Uuid().v4(),
      document: WorkDocument(
        kind: kind,
        schemaVersion: 2,
        progress: 'in_progress',
      ),
    ),
  );
  Future<void> _discard(WorkDraft draft) async {
    if (!_sync.reserve(draft.id)) return;
    try {
      final s = WorkStrings.of(context);
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(s.text('Discard local draft?', 'Ștergi ciorna locală?')),
          content: Text(
            s.text(
              'Unuploaded photos in this draft will be removed. Already uploaded revisions remain on the server. If an upload was interrupted, check the server list first.',
              'Fotografiile neîncărcate din această ciornă vor fi eliminate. Versiunile încărcate rămân pe server. Dacă încărcarea a fost întreruptă, verifică mai întâi lista de pe server.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(s.text('Cancel', 'Anulează')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(s.text('Discard', 'Șterge ciorna')),
            ),
          ],
        ),
      );
      if (accepted != true) return;
      try {
        await _store.remove(draft);
        if (mounted) await _load();
      } catch (failure) {
        if (mounted) setState(() => _error = failure.toString());
      }
    } finally {
      _sync.release(draft.id);
    }
  }

  Future<void> _open(String id) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => WorkDetailsPage(
          id: id,
          repository: _repository,
          shareFile: widget.services.shareFile,
          onEdit: (details) async {
            final existing = _drafts.where((draft) => draft.id == id);
            await _edit(
              existing.isNotEmpty
                  ? existing.first
                  : WorkDraft(
                id: id,
                document: details.document,
                expectedVersion: details.version,
                reason: details.document.inProgress
                    ? 'Continue work'
                    : '',
              ),
            );
          },
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _toggleGeneration(bool value) async {
    if (_settingsBusy) return;
    setState(() => _settingsBusy = true);
    try {
      final settings = await _repository.updateSettings(_settings, value);
      if (mounted) setState(() => _settings = settings);
    } catch (failure) {
      if (mounted) setState(() => _error = failure.toString());
    } finally {
      if (mounted) setState(() => _settingsBusy = false);
    }
  }

  String _serials(Map<String, dynamic> item) {
    final s = WorkStrings.of(context);
    final oldSerial = item['oldSerialNumber'] as String?;
    final newSerial = item['newSerialNumber'] as String?;
    final report = item['report'] as Map?;
    if (item['kind'] == 'pit') return '—';
    if (item['kind'] == 'replacement') {
      return '${s.serial(oldSerial, report?['oldSerialState'] as String?)} → ${s.serial(newSerial, report?['newSerialState'] as String?)}';
    }
    return s.serial(
      oldSerial ?? item['serialNumber'] as String?,
      report?['oldSerialState'] as String?,
    );
  }

  String _places(Map<String, dynamic> item) {
    final locations =
        (item['locations'] as List?)?.cast<String>() ?? const <String>[];
    return locations.isEmpty ? '' : '\n${locations.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.title),
        actions: [
          if (widget.user.isAdmin)
            IconButton(
              key: const ValueKey('openWorkReports'),
              tooltip: s.text('Work reports', 'Rapoarte lucrări'),
              icon: const Icon(Icons.table_view_outlined),
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => WorkReportsPage(
                    repository: _repository,
                    onOpen: _open,
                    shareFile: widget.services.shareFile,
                  ),
                ),
              ),
            ),
          IconButton(
            onPressed: _loading ? null : _load,
            icon: _loading
                ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ControlSafeArea(
        top: false,
        child: ListView(
          children: [
            if (_error != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(s.error(_error)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                s.text(
                  'Choose work type before taking photos',
                  'Alege tipul lucrării înainte de fotografiere',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final kind in WorkKind.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FilledButton.tonalIcon(
                  key: ValueKey('newWork:${kind.name}'),
                  onPressed: _localReady ? () => _newWork(kind) : null,
                  icon: Icon(switch (kind) {
                    WorkKind.replacement => Icons.swap_horiz,
                    WorkKind.repair => Icons.build_outlined,
                    WorkKind.removal => Icons.remove_circle_outline,
                    WorkKind.pit => Icons.landscape_outlined,
                  }),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(s.kind(kind)),
                  ),
                ),
              ),
            if (widget.user.isAdmin)
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const ValueKey('allowWorkQrGeneration'),
                      value: _settings.allowQrGeneration,
                      onChanged: _loading || _settingsBusy
                          ? null
                          : _toggleGeneration,
                      title: Text(
                        s.text(
                          'Allow new QR generation',
                          'Permite generarea de QR-uri noi',
                        ),
                      ),
                      subtitle: Text(
                        s.text(
                          'Existing QR scanning stays available.',
                          'Scanarea codurilor existente rămâne disponibilă.',
                        ),
                      ),
                    ),
                    SwitchListTile(
                      key: const ValueKey('showAllWork'),
                      value: _all,
                      onChanged: _loading
                          ? null
                          : (value) {
                        setState(() {
                          _all = value;
                          if (!value) _filters = _filters.withoutOwner();
                          _page = 1;
                          _items = [];
                          _total = 0;
                        });
                        _load();
                      },
                      title: Text(
                        s.text(
                          'Show all users’ work',
                          'Arată lucrările tuturor utilizatorilor',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_drafts.isNotEmpty) ...[
              const Divider(),
              Text(
                s.text(
                  'Local drafts — continue or retry',
                  'Ciorne locale — continuă sau reîncearcă',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final draft in _drafts)
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: Text(s.kind(draft.document.kind)),
                        subtitle: Text(
                          '${draft.document.kind == WorkKind.pit ? '—' : s.serial(draft.document.oldPole?.serialNumber, draft.document.oldPole?.serialState)}${draft.document.kind == WorkKind.replacement ? ' → ${s.serial(draft.document.newPole?.serialNumber, draft.document.newPole?.serialState)}' : ''}\n${draft.document.photos.length} ${s.text('photos', 'fotografii')}',
                        ),
                        isThreeLine: true,
                        onTap: _localReady && _sync.activeId != draft.id
                            ? () => _edit(draft)
                            : null,
                        trailing: IconButton(
                          onPressed: _sync.activeId == draft.id
                              ? null
                              : () => _discard(draft),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                      WorkUploadPanel(
                        state: draft.pendingChangeId == null
                            ? const WorkUploadState()
                            : _sync.states[draft.id] ??
                            const WorkUploadState(
                              phase: WorkUploadPhase.waiting,
                            ),
                        photoCount: draft.document.photos.length,
                        error: _sync.errors[draft.id],
                        onRetry:
                        draft.pendingChangeId != null &&
                            _sync.activeId != draft.id
                            ? () => _sync.retryNow(draft.id)
                            : null,
                      ),
                    ],
                  ),
                ),
            ],
            const Divider(),
            Text(
              s.text('Uploaded work', 'Lucrări încărcate'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            WorkListFilterPanel(
              filters: _filters,
              showOwner: widget.user.isAdmin && _all,
              busy: _loading,
              onApply: _applyFilters,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '${s.text('Page', 'Pagina')} $_page / ${_total == 0 ? 1 : (_total + 19) ~/ 20} · $_total ${s.text('results', 'rezultate')}',
                key: const ValueKey('workResultCount'),
              ),
            ),
            if (_repository is WorkExcelRepository)
              WorkExcelButton(
                key: const ValueKey('exportWorkExcel'),
                enabled: !_loading,
                shareFile: widget.services.shareFile,
                export: (token) =>
                    (_repository as WorkExcelRepository).exportExcel(
                      all: _all,
                      filters: _filters,
                      romanian:
                      Localizations.localeOf(context).languageCode == 'ro',
                      cancelToken: token,
                    ),
              ),
            if (_repository is WorkExportRepository)
              Align(
                alignment: Alignment.centerLeft,
                child: Builder(
                  builder: (anchor) => OutlinedButton.icon(
                    key: const ValueKey('exportWorkCsv'),
                    onPressed: _loading || _exportingCsv
                        ? null
                        : () => _exportCsv(anchor),
                    icon: SizedBox(
                      width: 20,
                      height: 20,
                      child: _exportingCsv
                          ? const CircularProgressIndicator(strokeWidth: 2)
                          : const Icon(Icons.table_view_outlined, size: 20),
                    ),
                    label: Text(
                      s.text('Export filtered CSV', 'Exportă CSV filtrat'),
                    ),
                  ),
                ),
              ),
            for (final item in _items)
              Card(
                child: ListTile(
                  onTap: () => _open(item['id'] as String),
                  title: Text(
                    '${s.kind(WorkKind.values.byName(item['kind'] as String))} · ${_serials(item)}',
                  ),
                  subtitle: Text(
                    '${item['owner']} · v${item['revision']} · ${item['photoCount']} ${s.text('photos', 'fotografii')}${_places(item)}${item['report'] is Map ? '\n${workStatusLabel(s, (item['report'] as Map)['status'] as String?)}' : ''}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              ),
            if (!_loading && _items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  s.text(
                    _filters.isEmpty
                        ? 'No uploaded work yet.'
                        : 'No work matches these filters.',
                    _filters.isEmpty
                        ? 'Nu există încă lucrări încărcate.'
                        : 'Nicio lucrare nu corespunde filtrelor.',
                  ),
                ),
              ),
            Wrap(
              spacing: 12,
              children: [
                TextButton(
                  key: const ValueKey('previousWorkPage'),
                  onPressed: !_loading && _page > 1
                      ? () {
                    setState(() => _page--);
                    _load();
                  }
                      : null,
                  child: Text(s.text('Previous', 'Înapoi')),
                ),
                TextButton(
                  key: const ValueKey('nextWorkPage'),
                  onPressed: !_loading && _page * 20 < _total
                      ? () {
                    setState(() => _page++);
                    _load();
                  }
                      : null,
                  child: Text(s.text('Next', 'Înainte')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class WorkDetailsPage extends StatefulWidget {
  const WorkDetailsPage({
    super.key,
    required this.id,
    required this.repository,
    required this.onEdit,
    this.shareFile,
  });
  final String id;
  final WorkRepository repository;
  final Future<void> Function(WorkDetails) onEdit;
  final WorkFileShare? shareFile;
  @override
  State<WorkDetailsPage> createState() => _WorkDetailsPageState();
}

class _WorkDetailsPageState extends State<WorkDetailsPage> {
  late Future<WorkDetails> _details = widget.repository.details(widget.id);
  final _zipBusy = ValueNotifier<bool>(false);
  bool get _exportingZip => _zipBusy.value;
  CancelToken? _exportCancel;
  @override
  void dispose() {
    _exportCancel?.cancel();
    _zipBusy.dispose();
    super.dispose();
  }

  Future<void> _exportZip(BuildContext anchor, int revision) async {
    final repository = widget.repository;
    if (_exportingZip || repository is! WorkExportRepository) return;
    final s = WorkStrings.of(context);
    final cancellation = CancelToken();
    _exportCancel = cancellation;
    _zipBusy.value = true;
    try {
      final bytes = await (repository as WorkExportRepository).exportZip(
        widget.id,
        revision: revision,
        cancelToken: cancellation,
      );
      if (!mounted || !anchor.mounted) return;
      await (widget.shareFile ?? shareWorkFile)(
        anchor,
        bytes,
        workZipFilename(widget.id, revision),
        'application/zip',
      );
    } catch (error) {
      if (mounted && !cancellation.isCancelled) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.error(error.toString()))));
      }
    } finally {
      if (identical(_exportCancel, cancellation)) _exportCancel = null;
      if (mounted) _zipBusy.value = false;
    }
  }

  Future<void> _history() async {
    final s = WorkStrings.of(context);
    try {
      final items = await widget.repository.history(widget.id);
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: Text(s.text('Change history', 'Istoricul modificărilor')),
            ),
            body: ControlSafeArea(
              top: false,
              child: ListView(
                children: [
                  for (final item in items)
                    Card(
                      child: ExpansionTile(
                        title: Text('v${item['revision']} · ${item['actor']}'),
                        subtitle: Text(
                          '${DateTime.parse(item['atUtc'] as String).toLocal()}\n${item['reason']}',
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  (item['changes'] as List)
                                      .map((value) => s.change(value as String))
                                      .join(', '),
                                ),
                                if (widget.repository is WorkExportRepository)
                                  _zipButton(s, item['revision'] as int),
                                _document(
                                  WorkDocument.fromJson(
                                    Map<String, dynamic>.from(
                                      item['document'] as Map,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.error(failure.toString()))));
      }
    }
  }

  Widget _zipButton(WorkStrings s, int revision) =>
      ValueListenableBuilder<bool>(
        valueListenable: _zipBusy,
        builder: (context, busy, _) => Builder(
          builder: (anchor) => OutlinedButton.icon(
            key: ValueKey('exportWorkZip:$revision'),
            onPressed: busy ? null : () => _exportZip(anchor, revision),
            icon: SizedBox(
              width: 20,
              height: 20,
              child: busy
                  ? const CircularProgressIndicator(strokeWidth: 2)
                  : const Icon(Icons.folder_zip_outlined, size: 20),
            ),
            label: Text('${s.text('Export ZIP', 'Exportă ZIP')} · v$revision'),
          ),
        ),
      );

  Widget _document(WorkDocument doc) {
    final s = WorkStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.kind(doc.kind), style: Theme.of(context).textTheme.titleLarge),
        if (doc.modern)
          Text(
            workStatusLabel(
              s,
              doc.inProgress
                  ? 'in_progress'
                  : switch (doc.kind) {
                WorkKind.replacement => 'replaced',
                WorkKind.repair => 'repaired',
                WorkKind.removal => 'removed',
                WorkKind.pit => 'pit',
              },
            ),
          ),
        if (doc.oldPole != null)
          SelectableText(
            '${s.text('Existing / old', 'Existent / vechi')}: ${s.serial(doc.oldPole!.serialNumber, doc.oldPole!.serialState)}${doc.oldPole!.ntetCode.isEmpty ? '' : '\nNTET: ${doc.oldPole!.ntetCode}'}',
          ),
        if (doc.newPole != null) ...[
          SelectableText(
            '${s.text('New', 'Nou')}: ${s.serial(doc.newPole!.serialNumber, doc.newPole!.serialState)}${doc.newPole!.ntetCode.isEmpty ? '' : '\nNTET: ${doc.newPole!.ntetCode}'}',
          ),
          if (!doc.modern || doc.newPole!.source == 'generated')
            WorkQrCard(pole: doc.newPole!),
        ],
        if (doc.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(doc.notes),
          ),
        for (final photo in doc.photos)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  Text(s.role(photo.role)),
                  SelectableText(
                    workPhotoName(widget.id, doc, doc.photos.indexOf(photo)),
                  ),
                  InkWell(
                    onTap: () => showWorkPhoto(
                      context,
                      photo,
                      widget.id,
                      widget.repository,
                    ),
                    child: WorkPhotoImage(
                      photo: photo,
                      workId: widget.id,
                      repository: widget.repository,
                    ),
                  ),
                  SelectableText(photo.overlayText),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.text('Work details', 'Detalii lucrare')),
        actions: [
          IconButton(onPressed: _history, icon: const Icon(Icons.history)),
        ],
      ),
      body: ControlSafeArea(
        top: false,
        child: FutureBuilder<WorkDetails>(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: TextButton(
                  onPressed: () => setState(
                        () => _details = widget.repository.details(widget.id),
                  ),
                  child: Text(s.text('Retry', 'Reîncearcă')),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final work = snapshot.data!;
            return ListView(
              children: [
                Text('${work.owner} · v${work.revision}'),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('editUploadedWork'),
                  onPressed: () async {
                    await widget.onEdit(work);
                    if (mounted) {
                      setState(
                            () => _details = widget.repository.details(widget.id),
                      );
                    }
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(
                    work.document.inProgress
                        ? s.text('Continue work', 'Continuă lucrarea')
                        : s.text(
                      'Edit — create a new revision',
                      'Modifică — creează o versiune nouă',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.repository is WorkExportRepository)
                  _zipButton(s, work.revision),
                const SizedBox(height: 12),
                _document(work.document),
              ],
            );
          },
        ),
      ),
    );
  }
}