import 'dart:async';

import 'package:flutter/material.dart';
import '../services/model_manager.dart';

const _bg = Color(0xFF09090B);
const _surface = Color(0xFF141417);
const _surface2 = Color(0xFF1C1C21);
const _border = Color(0xFF26262C);
const _text = Color(0xFFF4F4F5);
const _muted = Color(0xFFA1A1AA);
const _accent = Color(0xFF5EEAD4);
const _accentDim = Color(0x245EEAD4);
const _danger = Color(0xFFF87171);
const _warning = Color(0xFFFBBF24);
const _success = Color(0xFF34D399);

class ModelSelectorScreen extends StatefulWidget {
  final ModelManager manager;
  const ModelSelectorScreen({super.key, required this.manager});

  @override
  State<ModelSelectorScreen> createState() => _ModelSelectorScreenState();
}

class _ModelSelectorScreenState extends State<ModelSelectorScreen> {
  final Map<String, DownloadEvent> _downloads = {};
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.manager.downloadEvents.listen((e) {
      if (!mounted) return;
      setState(() {
        _downloads[e.modelId] = e;
        if (e.status == 'complete') {
          widget.manager.installed.add(e.modelId);
        }
        if (e.status == 'cancelled') {
          _downloads.remove(e.modelId);
        }
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.manager;
    final recommended = m.recommended;
    final others = m.catalog
        .where((x) => x.id != recommended?.id)
        .toList()
      ..sort((a, b) => a.fileSizeBytes.compareTo(b.fileSizeBytes));

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        title: const Text(
          'Modelos locales',
          style: TextStyle(color: _text, fontWeight: FontWeight.w700),
        ),
        iconTheme: const IconThemeData(color: _text),
      ),
      body: Column(
        children: [
          _banner(m),
          _floatingDownloads(),
          Expanded(
            child: m.catalog.isEmpty
                ? const Center(
                    child: Text(
                      'No hay modelos disponibles',
                      style: TextStyle(color: _muted),
                    ),
                  )
                : RefreshIndicator(
                    color: _accent,
                    backgroundColor: _surface,
                    onRefresh: () async {
                      try {
                        await m.refreshCatalog();
                      } catch (_) {}
                      if (mounted) setState(() {});
                    },
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      children: [
                        if (recommended != null) ...[
                          _sectionTitle('Recomendado para tu teléfono'),
                          const SizedBox(height: 8),
                          _card(recommended, highlighted: true),
                          const SizedBox(height: 24),
                        ],
                        if (others.isNotEmpty) ...[
                          _sectionTitle('Otros modelos'),
                          const SizedBox(height: 8),
                          ...others.map(
                            (x) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _card(x),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String t) => Text(
        t.toUpperCase(),
        style: const TextStyle(
          color: _muted,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      );

  Widget _banner(ModelManager m) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            const Icon(Icons.memory, color: _accent, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'RAM ${(m.ramTotalMb / 1024).toStringAsFixed(1)} GB · '
                'Libre ${m.storageFreeGb} GB · '
                '${m.online ? 'Online (${m.networkType})' : 'Sin conexión'}',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ),
          ],
        ),
      );

  Widget _floatingDownloads() {
    final active = _downloads.values
        .where((e) => e.status == 'downloading' || e.status == 'paused')
        .toList();
    if (active.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _accentDim,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _accent.withOpacity(0.35)),
      ),
      child: Column(
        children: active.map((e) {
          String name = e.modelId;
          try {
            name = widget.manager.catalog
                .firstWhere((x) => x.id == e.modelId)
                .name;
          } catch (_) {}
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.download_rounded,
                        color: _accent, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Instalando $name',
                        style: const TextStyle(
                          color: _accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${(e.progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(color: _accent, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: e.progress > 0 ? e.progress : null,
                    minHeight: 4,
                    backgroundColor: _border,
                    valueColor: const AlwaysStoppedAnimation(_accent),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _card(ModelInfo model, {bool highlighted = false}) {
    final m = widget.manager;
    final installed = m.isInstalled(model.id);
    final active = m.isActive(model.id);
    final dl = _downloads[model.id];
    final fit = m.fitLabel(model);
    final fitColor = fit == 'Fluido'
        ? _success
        : fit == 'Puede ir lento'
            ? _warning
            : _danger;

    return Container(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active
              ? _accent.withOpacity(0.5)
              : highlighted
                  ? _accent.withOpacity(0.25)
                  : _border,
          width: active ? 1.4 : 1,
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  model.name,
                  style: const TextStyle(
                    color: _text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (installed)
                IconButton(
                  icon: const Icon(Icons.delete_outline,
                      color: _muted, size: 20),
                  onPressed: () async {
                    await m.delete(model);
                    setState(() {});
                  },
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            model.description,
            style: const TextStyle(color: _muted, fontSize: 12),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _chip(Icons.save_outlined, model.sizeLabel),
              _chip(Icons.memory_outlined, '${model.minRamMb} MB min'),
              _chip(Icons.speed_outlined,
                  '~${model.estimatedSpeedTokPerSec} tok/s'),
              _chip(Icons.circle, fit, color: fitColor),
            ],
          ),
          const SizedBox(height: 12),
          _action(model, installed, active, dl),
        ],
      ),
    );
  }

  Widget _chip(IconData i, String t, {Color? color}) {
    final c = color ?? _muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: _surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(i, color: c, size: 12),
          const SizedBox(width: 5),
          Text(t, style: TextStyle(color: c, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _action(
      ModelInfo model, bool installed, bool active, DownloadEvent? dl) {
    if (dl?.status == 'downloading' || dl?.status == 'paused') {
      return Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: dl!.progress > 0 ? dl.progress : null,
                minHeight: 8,
                backgroundColor: _border,
                valueColor: const AlwaysStoppedAnimation(_accent),
              ),
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: () => widget.manager.cancel(model.id),
            style: TextButton.styleFrom(foregroundColor: _danger),
            child: const Text('Cancelar'),
          ),
        ],
      );
    }

    if (dl?.status == 'error') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Error: ${dl!.error ?? 'desconocido'}',
            style: const TextStyle(color: _danger, fontSize: 11),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Reintentar'),
              onPressed: () => widget.manager.install(model),
              style: ElevatedButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: _bg,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (installed) {
      if (active) {
        return const Row(
          children: [
            Icon(Icons.check_circle, color: _success, size: 16),
            SizedBox(width: 6),
            Text('Instalado y en uso',
                style: TextStyle(color: _success, fontSize: 12)),
          ],
        );
      }
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.play_arrow_rounded, size: 16),
          label: const Text('Usar este modelo'),
          onPressed: () async {
            await widget.manager.setActive(model.id);
            setState(() {});
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: _accent,
            side: BorderSide(color: _accent.withOpacity(0.4)),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        icon: const Icon(Icons.download_rounded, size: 16),
        label: const Text('Instalar'),
        onPressed: () => widget.manager.install(model),
        style: ElevatedButton.styleFrom(
          backgroundColor: _accent,
          foregroundColor: _bg,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}