import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ModelInfo {
  final String id;
  final String name;
  final String description;
  final String parameters;
  final String quantization;
  final int fileSizeBytes;
  final int minRamMb;
  final int recommendedRamMb;
  final int estimatedSpeedTokPerSec;
  final int contextWindow;
  final String filename;
  final String downloadUrl;
  final String tier;
  final bool recommended;

  ModelInfo({
    required this.id,
    required this.name,
    required this.description,
    required this.parameters,
    required this.quantization,
    required this.fileSizeBytes,
    required this.minRamMb,
    required this.recommendedRamMb,
    required this.estimatedSpeedTokPerSec,
    required this.contextWindow,
    required this.filename,
    required this.downloadUrl,
    required this.tier,
    required this.recommended,
  });

  factory ModelInfo.fromJson(Map<String, dynamic> j) => ModelInfo(
        id: j['id'] as String,
        name: j['name'] as String,
        description: (j['description'] ?? '') as String,
        parameters: (j['parameters'] ?? '') as String,
        quantization: (j['quantization'] ?? '') as String,
        fileSizeBytes: (j['fileSizeBytes'] as num?)?.toInt() ?? 0,
        minRamMb: (j['minRamMb'] as num?)?.toInt() ?? 0,
        recommendedRamMb: (j['recommendedRamMb'] as num?)?.toInt() ?? 0,
        estimatedSpeedTokPerSec:
            (j['estimatedSpeedTokPerSec'] as num?)?.toInt() ?? 0,
        contextWindow: (j['contextWindow'] as num?)?.toInt() ?? 4096,
        filename: (j['filename'] ?? '') as String,
        downloadUrl: (j['downloadUrl'] ?? '') as String,
        tier: (j['tier'] ?? 'light') as String,
        recommended: (j['recommended'] as bool?) ?? false,
      );

  String get sizeLabel {
    if (fileSizeBytes >= 1024 * 1024 * 1024) {
      return '${(fileSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  }
}

class DownloadEvent {
  final String modelId;
  final String status;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final String? path;
  final String? error;

  DownloadEvent({
    required this.modelId,
    required this.status,
    this.progress = 0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.path,
    this.error,
  });

  factory DownloadEvent.fromMap(Map<dynamic, dynamic> m) => DownloadEvent(
        modelId: m['modelId'] as String,
        status: m['status'] as String,
        progress: (m['progress'] as num?)?.toDouble() ?? 0,
        receivedBytes: (m['receivedBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (m['totalBytes'] as num?)?.toInt() ?? 0,
        path: m['path'] as String?,
        error: m['error'] as String?,
      );
}

class ModelManager {
  static const _prefActive = 'orbit_active_model';
  static const _prefInstalled = 'orbit_installed_models';
  static const _prefActivePath = 'orbit_active_model_path';
  static const _prefActiveFile = 'orbit_active_model_file';

  static const _channelHardware = MethodChannel('orbit/hardware');
  static const _channelDownload = MethodChannel('orbit/download');
  static const _channelLlm = MethodChannel('orbit/llm');
  static const _eventDownload = EventChannel('orbit/download_events');

  final _downloadController = StreamController<DownloadEvent>.broadcast();
  StreamSubscription? _dlSub;

  List<ModelInfo> catalog = [];
  Set<String> installed = {};
  String? activeId;
  int ramTotalMb = 0;
  int storageFreeGb = 0;
  bool online = false;
  String networkType = 'none';
  String modelsDir = '';
  String _catalogUrl = 'https://orbit.dictolat.workers.dev/data/models.json';

  Stream<DownloadEvent> get downloadEvents => _downloadController.stream;

  Future<void> init({String? catalogUrl}) async {
    final info = await _channelHardware.invokeMethod('getInfo');
    if (info != null) {
      ramTotalMb = (info['ramTotalMb'] as num?)?.toInt() ?? 0;
      storageFreeGb = ((info['storageFreeGb'] as num?) ?? 0).round();
      online = (info['online'] as bool?) ?? false;
      networkType = (info['networkType'] as String?) ?? 'none';
      modelsDir = (info['modelsDir'] as String?) ?? '';
    }

    final prefs = await SharedPreferences.getInstance();
    installed = (prefs.getStringList(_prefInstalled) ?? []).toSet();
    activeId = prefs.getString(_prefActive);

    _dlSub ??= _eventDownload.receiveBroadcastStream().listen((e) {
      if (e is Map) {
        final ev = DownloadEvent.fromMap(e);
        _downloadController.add(ev);
        if (ev.status == 'complete') {
          installed.add(ev.modelId);
          _persistInstalled();
        }
      }
    });

    try {
      await fetchCatalog(catalogUrl ?? _catalogUrl);
    } catch (_) {}

    await syncDownloads();
    await _cleanOrphanInstalled();
  }

  Future<void> syncDownloads() async {
    try {
      final list = await _channelDownload.invokeMethod<List>('activeDownloads');
      if (list != null) {
        for (final item in list) {
          if (item is Map) {
            final ev = DownloadEvent.fromMap(item);
            _downloadController.add(ev);
            if (ev.status == 'complete') {
              installed.add(ev.modelId);
            }
          }
        }
      }
    } catch (_) {}

    if (modelsDir.isNotEmpty && catalog.isNotEmpty) {
      for (final m in catalog) {
        final f = File('$modelsDir/${m.filename}');
        final part = File('$modelsDir/${m.filename}.part');
        if (await f.exists() && !await part.exists()) {
          final len = await f.length();
          if (len > 0 && (m.fileSizeBytes <= 0 || len == m.fileSizeBytes)) {
            installed.add(m.id);
          }
        }
      }
    }
    await _persistInstalled();
  }

  Future<void> fetchCatalog(String url) async {
    final res = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Catálogo HTTP ${res.statusCode}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final rawList = data['models'] as List;
    catalog = [
      for (final item in rawList)
        if (item is Map) ModelInfo.fromJson(Map<String, dynamic>.from(item)),
    ];
    _catalogUrl = url;
  }

  Future<void> refreshCatalog() => fetchCatalog(_catalogUrl);

  Future<void> _cleanOrphanInstalled() async {
    if (modelsDir.isEmpty || catalog.isEmpty) return;
    final dir = Directory(modelsDir);
    final valid = <String>{};
    for (final m in catalog) {
      if (!installed.contains(m.id)) continue;
      final f = File('${dir.path}/${m.filename}');
      if (await f.exists() && await f.length() > 0) valid.add(m.id);
    }
    installed = valid;
    await _persistInstalled();
  }

  Future<void> _persistInstalled() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefInstalled, installed.toList());
  }

  ModelInfo? get recommended {
    if (catalog.isEmpty || ramTotalMb == 0) return null;
    final fitting = catalog
        .where((m) => m.recommendedRamMb <= ramTotalMb)
        .toList()
      ..sort((a, b) => b.recommendedRamMb.compareTo(a.recommendedRamMb));
    if (fitting.isEmpty) return catalog.first;
    final flagged = fitting.where((m) => m.recommended).toList();
    return flagged.isNotEmpty ? flagged.first : fitting.first;
  }

  String fitLabel(ModelInfo m) {
    if (ramTotalMb == 0) return 'RAM desconocida';
    if (ramTotalMb >= m.recommendedRamMb) return 'Fluido';
    if (ramTotalMb >= m.minRamMb) return 'Puede ir lento';
    return 'No recomendado';
  }

  bool isInstalled(String id) => installed.contains(id);
  bool isActive(String id) => activeId == id;

  Future<void> install(ModelInfo m) async {
    if (installed.contains(m.id)) return;
    await _channelDownload.invokeMethod('start', {
      'modelId': m.id,
      'url': m.downloadUrl,
      'filename': m.filename,
      'expectedBytes': m.fileSizeBytes,
    });
  }

  Future<void> cancel(String id) async {
    await _channelDownload.invokeMethod('cancel', {'modelId': id});
  }

  Future<void> delete(ModelInfo m) async {
    await _channelDownload
        .invokeMethod('deleteFile', {'filename': m.filename});
    installed.remove(m.id);
    await _persistInstalled();

    if (activeId == m.id) {
      activeId = null;
      try {
        await _channelLlm.invokeMethod('unload');
      } catch (_) {}
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefActive);
      await prefs.remove(_prefActivePath);
      await prefs.remove(_prefActiveFile);
    }
  }

  Future<void> setActive(String id, {bool loadNow = true}) async {
    if (!installed.contains(id)) return;
    if (activeId != null && activeId != id) {
      try {
        await _channelLlm.invokeMethod('unload');
      } catch (_) {}
    }
    activeId = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefActive, id);

    try {
      final m = catalog.firstWhere((x) => x.id == id);
      if (modelsDir.isNotEmpty) {
        final p = '$modelsDir/${m.filename}';
        await prefs.setString(_prefActivePath, p);
        await prefs.setString(_prefActiveFile, m.filename);
      }
    } catch (_) {}

    if (loadNow) await loadActiveModel();
  }

  ModelInfo? get activeModel {
    if (activeId == null) return null;
    try {
      return catalog.firstWhere((m) => m.id == activeId);
    } catch (_) {
      return null;
    }
  }

  Future<String?> activeModelPath() async {
    final m = activeModel;
    if (m != null && modelsDir.isNotEmpty) {
      final f = File('$modelsDir/${m.filename}');
      if (await f.exists()) return f.path;
    }

    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefActivePath);
    if (saved != null && saved.isNotEmpty && await File(saved).exists()) {
      return saved;
    }
    return null;
  }

  Future<bool> loadActiveModel({int nCtx = 1024}) async {
    final path = await activeModelPath();
    if (path == null) return false;
    final cores = Platform.numberOfProcessors.clamp(1, 2);
    final ok = await _channelLlm.invokeMethod<bool>('loadModel', {
      'path': path,
      'nCtx': nCtx,
      'nThreads': cores,
    });
    return ok ?? false;
  }

  Future<void> stopGeneration() async {
    await _channelLlm.invokeMethod('stop');
  }

  Future<void> unload() async {
    await _channelLlm.invokeMethod('unload');
  }

  void dispose() {
    _dlSub?.cancel();
    _downloadController.close();
  }
}
