part of 'controller.dart';

String _initialSessionTitle(String prompt) {
  final line = prompt.trim().replaceAll(RegExp(r'\s+'), ' ');
  return line.characters.take(15).toString().trimRight();
}

class _NoDispatch implements Exception {
  const _NoDispatch();
}

extension StudioGeneration on StudioController {
  ProviderConfig _providerFor(StudioRow snapshot) {
    final provider = providers.entries
        .where((p) => p.id == snapshot['providerId'])
        .firstOrNull;
    if (provider == null ||
        !provider.enabled ||
        !provider.models.contains(snapshot['model'])) {
      throw const StudioError('provider');
    }
    if (snapshot.containsKey('expectedBaseUrl') &&
        provider.baseUrl != snapshot['expectedBaseUrl']) {
      throw const StudioError('endpoint');
    }
    return provider;
  }

  Future<void> submit() {
    final target = activeId;
    return _atomic(() async {
      _editable(target);
      if (hasPendingGallery) throw const StudioError('preparing');
      final text = prompt;
      if (text.trim().isEmpty || text.length > 32000) {
        throw const StudioError('prompt');
      }
      final options = settings, refs = references;
      if (refs.length > 4) throw const StudioError('refLimit');
      final provider = _providerFor(options), batchId = newId(), now = _now();
      final count = options['count'] as int;
      if (count < 1 || count > 4) throw const StudioError('settings');
      final session = store.get('sessions', target), slot = _slot(target);
      final sequence = (session?['sequence'] as int? ?? 0) + 1;
      final batch = {
        'id': batchId,
        'sessionId': target,
        'sequence': sequence,
        'createdAt': now,
        'prompt': text,
        'references': refs,
        ...options,
        'providerName': provider.name,
        'expectedBaseUrl': provider.baseUrl,
        'editField': provider.editField,
        'size': studioSize(options['ratio'], options['resolution']),
      };
      final ids = List.generate(count, (_) => newId());
      await _withBackgroundWork(() async {
        for (final ref in refs) {
          await _validateRef(ref);
        }
        await store.batch([
          StoreChange.put('sessions', target, {
            ...?session,
            'id': target,
            if (session == null) 'title': _initialSessionTitle(text),
            'createdAt': session?['createdAt'] ?? now,
            'updatedAt': now,
            'sequence': sequence,
          }),
          StoreChange.put('batches', batchId, batch),
          for (var i = 0; i < count; i++)
            StoreChange.put('items', ids[i], {
              'id': ids[i],
              'sessionId': target,
              'batchId': batchId,
              'index': i,
              'status': 'queued',
            }),
          StoreChange.remove('drafts', slot),
          StoreChange.put('studio', 'settings', options),
        ]);
      }, () => _enqueue(provider.id, ids));
      editorVersion++;
      _changed();
      _pump();
    });
  }

  Future<void> retry(String id, {bool confirmBilling = false}) => _atomic(
    () async {
      final row = store.get('items', id);
      if (row == null ||
          _workers.contains(id) ||
          _localLocks.contains(id) ||
          _queues.values.any((queue) => queue.contains(id))) {
        throw const StudioError('busy');
      }
      final state = status(row);
      if (!{'failed', 'notSent', 'uncertain', 'resultLost'}.contains(state)) {
        throw const StudioError('busy');
      }
      if ((state == 'uncertain' || state == 'resultLost') && !confirmBilling) {
        throw const StudioError('billing');
      }
      final batch = store.get('batches', row['batchId']);
      if (batch == null || store.get('sessions', row['sessionId']) == null) {
        throw const StudioError('draftChanged');
      }
      _providerFor(batch);
      await _withBackgroundWork(() async {
        for (final ref in studioRefs(batch)) {
          await _validateRef(ref);
        }
        await store.put('items', id, {
          ...row,
          'status': 'queued',
          'startedAt': null,
          'attemptId': null,
          'error': null,
          'endedAt': null,
        });
      }, () => _enqueue(batch['providerId'], [id]));
      _writeFailures.remove(id);
      _diagnostics.remove(id);
      _pump();
      _changed();
    },
  );

  // Keep the service across idle RPM waits as well as active transfers. Starting
  // it at the UI action (not from a worker) avoids background launch restrictions.
  Future<void> _withBackgroundWork(
    Future<void> Function() persist,
    void Function() enqueue,
  ) async {
    _backgroundPreparations++;
    try {
      final protect = protectGeneration;
      if (protect != null) {
        try {
          await (_backgroundStart ??= protect(true));
        } catch (_) {
          throw const StudioError('backgroundUnavailable');
        }
      }
      if (_disposed) throw const StudioError('busy');
      await persist();
      enqueue();
    } finally {
      _backgroundPreparations--;
      _releaseBackgroundIfIdle();
    }
  }

  void _releaseBackgroundIfIdle() {
    if (_backgroundStart == null ||
        _backgroundPreparations != 0 ||
        (!_disposed &&
            (_queues.isNotEmpty ||
                _workers.isNotEmpty ||
                _localPermits.isNotEmpty ||
                _localWorkers > 0))) {
      return;
    }
    _backgroundStart = null;
    // Android also stops the service when the engine is torn down.
    unawaited(protectGeneration!(false).catchError((Object _) {}));
  }

  static const _rateWindow = 60000;

  List<int> _recentDispatches(String providerId, int now) => [
    for (final time
        in (store.get(providerDispatchBucket, providerId)?['times'] as List? ??
                const [])
            .whereType<int>())
      if (time > now - _rateWindow) time,
  ]..sort();

  int? _nextDispatch(ProviderConfig provider, List<int> times) =>
      times.length < provider.rpm
      ? null
      : times[times.length - provider.rpm] + _rateWindow;

  int? _blockedUntil(String id, int now) {
    final row = store.get('items', id);
    final batchId = row?['batchId'];
    if (batchId is! String) return null;
    final batch = store.get('batches', batchId);
    if (batch == null) return null;
    try {
      final provider = _providerFor(batch);
      return _nextDispatch(provider, _recentDispatches(provider.id, now));
    } on StudioError {
      // Let the worker surface an invalid provider immediately, even at quota.
      return null;
    }
  }

  void _enqueue(String providerId, Iterable<String> ids) {
    (_queues[providerId] ??= Queue<String>()).addAll(ids);
  }

  void _dequeue(String providerId, String id) {
    final queue = _queues[providerId];
    if (queue == null) return;
    queue.remove(id);
    if (queue.isEmpty) _queues.remove(providerId);
  }

  // One preflight per provider preserves FIFO, not one per app. Release the
  // claim at durable dispatch, not when the upstream finally returns a result.
  // The timer only wakes the scheduler; each queue has its own rolling window.
  void _pump() {
    if (_disposed) return;
    _rateTimer?.cancel();
    _rateTimer = null;
    while (_localWorkers < 2 && _localPermits.isNotEmpty) {
      final id = _localPermits.keys.first;
      _localWorkers++;
      _localPermits.remove(id)!.complete();
    }
    final now = dispatchNow();
    int? earliest;
    for (final entry in _queues.entries) {
      final providerId = entry.key, id = entry.value.first;
      if (_claiming.contains(providerId) || _workers.contains(id)) continue;
      final wait = _blockedUntil(id, now);
      if (wait != null) {
        if (earliest == null || wait < earliest) earliest = wait;
        continue;
      }
      _claiming.add(providerId);
      _workers.add(id);
      unawaited(
        _work(providerId, id).whenComplete(() {
          _workers.remove(id);
          _changed();
          _pump();
        }),
      );
    }
    if (earliest != null) {
      _rateTimer = Timer(
        Duration(
          milliseconds: (earliest - dispatchNow()).clamp(0, _rateWindow),
        ),
        _pump,
      );
    }
    _releaseBackgroundIfIdle();
  }

  Future<void> _work(String providerId, String id) async {
    var fallback = 'notSent', dequeue = true, releasedClaim = false;
    void releaseClaim() {
      if (releasedClaim) return;
      releasedClaim = true;
      if (dequeue) _dequeue(providerId, id);
      _claiming.remove(providerId);
      _pump();
    }

    try {
      final job = await _atomic(() async {
        final row = store.get('items', id);
        if (_disposed ||
            _queues[providerId]?.first != id ||
            row == null ||
            row['status'] != 'queued') {
          return null;
        }
        final batch = store.get('batches', row['batchId'])!;
        _providerFor(batch);
        for (final ref in studioRefs(batch)) {
          await _validateRef(ref);
        }
        final file = await library.staging(id);
        // Do not replace a returned result with another paid request.
        if (store.get('images', id) != null) {
          await _setState(id, 'success');
          return null;
        }
        if (store.get('mediaWrites', id) != null || await file.exists()) {
          await _setState(id, 'saveFailed', 'storage');
          return null;
        }
        return (batch, file);
      });
      if (job == null || _disposed) return;
      final (batch, file) = job;
      final staged = await providers.generate(
        providerId: batch['providerId'],
        expectedBaseUrl: batch['expectedBaseUrl'],
        model: batch['model'],
        editField: batch['editField'],
        prompt: batch['prompt'],
        size: batch['size'],
        quality: batch['quality'],
        references: [
          for (final ref in studioRefs(batch)) library.resolve(ref['path']),
        ],
        destination: file,
        authorizeDispatch: () async {
          await _atomic(() async {
            final row = store.get('items', id);
            if (_disposed ||
                _queues[providerId]?.first != id ||
                row == null ||
                row['status'] != 'queued') {
              throw const _NoDispatch();
            }
            final provider = _providerFor(batch), now = dispatchNow();
            final times = _recentDispatches(provider.id, now);
            if (_nextDispatch(provider, times) != null) {
              // Settings may have changed during preflight. Preserve FIFO.
              dequeue = false;
              throw const _NoDispatch();
            }
            await store.batch([
              StoreChange.put('items', id, {
                ...row,
                'status': 'sending',
                'attemptId': newId(),
                'startedAt': now,
              }),
              StoreChange.put(providerDispatchBucket, provider.id, {
                'times': [...times, now],
              }),
            ]);
          });
          if (_disposed) throw const _NoDispatch();
          fallback = 'uncertain';
          releaseClaim();
        },
      );
      fallback = 'saveFailed';
      await _saveLocal(id, batch, staged);
    } on _NoDispatch {
      // Nothing went to the network: this item was removed or still waiting.
    } on GenerationFailure catch (e) {
      final state = e.download != null
          ? 'downloadFailed'
          : _providerFailureState(e);
      await _endSafely(id, state, e.code, e.diagnostic);
    } on StudioError catch (e) {
      await _endSafely(id, 'failed', e.code);
    } catch (_) {
      await _endSafely(id, fallback, 'storage');
    } finally {
      releaseClaim();
    }
  }

  String _providerFailureState(GenerationFailure e) => switch (e.code) {
    'download' ||
    'downloadFailed' ||
    'downloadExpired' ||
    'downloadUrl' ||
    'responseLimit' ||
    'invalidImage' ||
    'imageDimensions' ||
    'invalidResponse' ||
    'saveFailed' ||
    'resultInterrupted' => 'resultLost',
    'badImage' || 'noImage' || 'bad_image' || 'no_image' => 'resultLost',
    _ => e.uncertain ? 'uncertain' : 'failed',
  };
  Future<void> _setState(String id, String next, [String? error]) async {
    final row = store.get('items', id);
    if (row == null) return;
    final orphan = store.get('sessions', row['sessionId']) == null;
    if (orphan &&
        !{
          'saving',
          'downloading',
          'saveFailed',
          'downloadFailed',
        }.contains(next)) {
      await store.batch([
        StoreChange.remove('items', id),
        if (items(row['batchId']).length == 1)
          StoreChange.remove('batches', row['batchId']),
      ]);
      await _collectReleased();
    } else {
      await store.put('items', id, {
        ...row,
        'status': next,
        'error': error,
        if (!_busyStates.contains(next)) 'endedAt': _now(),
      });
    }
    _writeFailures.remove(id);
  }

  Future<void> _endSafely(
    String id,
    String next, [
    String? error,
    ProviderDiagnostic? diagnostic,
  ]) async {
    _diagnostics.remove(id);
    final row = store.get('items', id);
    if (diagnostic != null &&
        row != null &&
        store.get('sessions', row['sessionId']) != null) {
      if (_diagnostics.length >= 128) {
        _diagnostics.remove(_diagnostics.keys.first);
      }
      _diagnostics[id] = diagnostic;
    }
    try {
      await _atomic(() => _setState(id, next, error));
    } catch (_) {
      _writeFailures[id] = next;
      notice = 'storage';
      _changed();
    }
  }

  Future<void> _saveLocal(String id, StudioRow batch, File file) async {
    if (store.get('images', id) == null) {
      await _atomic(() => _setState(id, 'saving'));
      try {
        await library.saveResult(id, file, {
          for (final key in [
            'prompt',
            'providerId',
            'providerName',
            'model',
            'size',
            'ratio',
            'resolution',
            'quality',
            'references',
          ])
            key: batch[key],
          'createdAt': _now(),
        });
      } on MediaValidationException {
        if (await file.exists()) await file.delete();
        await _endSafely(id, 'resultLost', 'badImage');
        return;
      }
    }
    await _endSafely(id, 'success');
  }

  // Download-only and local save retries have their own bounded budget and
  // never consume generation RPM or delay another provider's dispatch.
  Future<void> _reserveLocal(String id) async {
    final ticket = Completer<void>();
    await _withBackgroundWork(() async {}, () {
      _localPermits[id] = ticket;
    });
    _pump();
    _changed();
    return ticket.future;
  }

  Future<void> retryDownload(String id) async {
    if (!_localLocks.add(id)) throw const StudioError('busy');
    _changed();
    var received = false, reserved = false;
    try {
      final row = store.get('items', id);
      if (row == null ||
          status(row) != 'downloadFailed' ||
          _workers.contains(id)) {
        throw const StudioError('busy');
      }
      await _reserveLocal(id);
      reserved = true;
      final staged = await library.staging(id);
      if (!providers.canRetryDownload(staged)) {
        await _endSafely(id, 'resultLost', 'download');
        return;
      }
      final batch = store.get('batches', row['batchId'])!;
      await _atomic(() => _setState(id, 'downloading'));
      final file = await providers.retryStagedDownload(destination: staged);
      received = true;
      await _saveLocal(id, batch, file);
    } on StudioError {
      rethrow;
    } on GenerationFailure catch (e) {
      await _endSafely(
        id,
        e.download == null ? 'resultLost' : 'downloadFailed',
        e.code,
        e.diagnostic,
      );
    } catch (_) {
      await _endSafely(
        id,
        received ? 'saveFailed' : 'downloadFailed',
        'storage',
      );
    } finally {
      if (reserved) {
        _localWorkers--;
        _pump();
      }
      _localLocks.remove(id);
      _changed();
    }
  }

  Future<void> retrySave(String id) async {
    if (!_localLocks.add(id)) throw const StudioError('busy');
    _changed();
    var reserved = false;
    try {
      final row = store.get('items', id);
      if (row == null || status(row) != 'saveFailed' || _workers.contains(id)) {
        throw const StudioError('busy');
      }
      await _reserveLocal(id);
      reserved = true;
      final batch = store.get('batches', row['batchId'])!;
      final file = await library.staging(id);
      if (store.get('images', id) == null &&
          store.get('mediaWrites', id) == null &&
          !await file.exists()) {
        await _endSafely(id, 'resultLost', 'missingResult');
        return;
      }
      await _saveLocal(id, batch, file);
    } on StudioError {
      rethrow;
    } catch (_) {
      await _endSafely(id, 'saveFailed', 'storage');
      throw const StudioError('storage');
    } finally {
      if (reserved) {
        _localWorkers--;
        _pump();
      }
      _localLocks.remove(id);
      _changed();
    }
  }

  Future<void> _recover() async {
    for (final row in store.all('items').toList()) {
      final state = row['status'], id = row['id'] as String;
      if (!_busyStates.contains(state) &&
          state != 'saveFailed' &&
          state != 'downloadFailed') {
        continue;
      }
      if (store.get('images', id) != null) {
        await _endSafely(id, 'success');
        continue;
      }
      if (library.deferredWrites.contains(id)) {
        await _endSafely(id, 'saveFailed', 'storage');
        continue;
      }
      if (state == 'queued') {
        await _endSafely(id, 'notSent');
        continue;
      }
      final batch = store.get('batches', row['batchId']);
      try {
        final file = await library.staging(id);
        if (await file.exists() && batch != null) {
          await _saveLocal(id, batch, file);
        } else if (state == 'saving' || state == 'saveFailed') {
          await _endSafely(
            id,
            store.get('mediaWrites', id) != null ? 'saveFailed' : 'resultLost',
            'missingResult',
          );
        } else if (state == 'downloadFailed' || state == 'downloading') {
          await _endSafely(id, 'resultLost', 'download');
        } else {
          await _endSafely(id, 'uncertain', 'interrupted');
        }
      } catch (_) {
        await _endSafely(id, 'saveFailed', 'storage');
      }
    }
  }

  Future<void> deleteSession(String id) => _atomic(() async {
    final changes = [
      StoreChange.remove('sessions', id),
      StoreChange.remove('drafts', id),
    ];
    final cancel = <String>{};
    for (final batch
        in store.all('batches').where((b) => b['sessionId'] == id)) {
      var keep = false;
      for (final row in items(batch['id'])) {
        final key = row['id'] as String;
        if ({
          'sending',
          'saving',
          'downloading',
          'saveFailed',
          'downloadFailed',
        }.contains(status(row))) {
          keep = true;
          continue;
        }
        cancel.add(key);
        changes.add(StoreChange.remove('items', key));
      }
      if (!keep) changes.add(StoreChange.remove('batches', batch['id']));
    }
    await store.batch(changes);
    await _collectReleased();
    for (final queue in _queues.values) {
      queue.removeWhere(cancel.contains);
    }
    _queues.removeWhere((_, queue) => queue.isEmpty);
    for (final key in cancel) {
      _writeFailures.remove(key);
      _diagnostics.remove(key);
    }
    if (activeId == id) {
      activeId = history.firstOrNull?['id'] ?? _newComposerId();
      editorVersion++;
    }
    _pump();
    _changed();
  });
}
