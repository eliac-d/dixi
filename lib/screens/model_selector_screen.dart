import 'dart:async';

import 'package:flutter/material.dart';
import '../services/model_manager.dart';

const _bg = Color(0xFF000000);
const _surface = Color(0xFF0C0C0F);
const _surface2 = Color(0xFF15151A);
const _border = Color(0xFF222229);
const _text = Color(0xFFF5F5F7);
const _muted = Color(0xFF8E8E98);
const _primary = Color(0xFFFFFFFF);
const _silver = Color(0xFFD4D4DC);
const _danger = Color(0xFFF87171);
const _warning = Color(0xFFFBBF24);
const _success = Color(0xFF4ADE80);

class ModelSelectorScreen extends StatefulWidget {
  final ModelManager manager;
  const ModelSelectorScreen({super.key, required this.manager});

  @override
  State<ModelSelectorScreen> createState() => _ModelSelectorScreenState();
}

class _ModelSelectorScreenState extends State<ModelSelectorScreen> {
  final Map<String, DownloadEvent> _downloads = {};
  StreamSubscription? _sub;
  bool _refreshing = false;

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

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.manager.refreshCatalog();
    } catch (_) {}
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _confirmDelete(ModelInfo model) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: _border),
        ),
        title: const Text(
          'Eliminar modelo',
          style: TextStyle(
            color: _text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          '¿Eliminar ${model.name} (${model.sizeLabel}) de tu teléfono?',
          style: const TextStyle(color: _muted, fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: _muted),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: _danger),
            child: const Text(
              'Eliminar',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await widget.manager.delete(model);
      if (mounted) setState(() {});
    }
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
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        title: const Text(
          'Modelos locales',
          style: TextStyle(
            color: _text,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        iconTheme: const IconThemeData(color: _text),
        actions: [
          IconButton(
            onPressed: _refreshing ? null : _refresh,
            icon: _refreshing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _text,
                    ),
                  )
                : const Icon(Icons.refresh_rounded, color: _muted, size: 21),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          _deviceBar(m),
          _floatingDownloads(),
          Expanded(
            child: m.catalog.isEmpty
                ? const Center(
                    child: Text(
                      'No hay modelos disponibles',
                      style: TextStyle(color: _muted, fontSize: 13),
                    ),
                  )
                : RefreshIndicator(
                    color: _bg,
                    backgroundColor: _primary,
                    onRefresh: _refresh,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                      children: [
                        if (recommended != null) ...[
                          _sectionTitle('Recomendado'),
                          const SizedBox(height: 8),
                          _card(recommended, highlighted: true),
                          const SizedBox(height: 22),
                        ],
                        if (others.isNotEmpty) ...[
                          _sectionTitle('Todos los modelos'),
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

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          t.toUpperCase(),
          style: const TextStyle(
            color: _muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.0,
          ),
        ),
      );

  Widget _deviceBar(ModelManager m) => Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            _specTile(
              'RAM',
              '${(m.ramTotalMb / 1024).toStringAsFixed(1)} GB',
            ),
            Container(width: 1, height: 26, color: _border),
            _specTile('Libre', '${m.storageFreeGb} GB'),
            Container(width: 1, height: 26, color: _border),
            _specTile('Red', m.online ? m.networkType : 'Offline'),
          ],
        ),
      );

  Widget _specTile(String label, String value) => Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: _muted,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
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
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _primary.withOpacity(0.24)),
      ),
      child: Column(
        children: active.asMap().entries.map((entry) {
          final isLast = entry.key == active.length - 1;
          final e = entry.value;
          String name = e.modelId;
          try {
            name = widget.manager.catalog
                .firstWhere((x) => x.id == e.modelId)
                .name;
          } catch (_) {}
          return Padding(
            padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.downloading_rounded,
                      color: _primary,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Descargando $name',
                        style: const TextStyle(
                          color: _text,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${(e.progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        color: _text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: e.progress > 0 ? e.progress : null,
                    minHeight: 4,
                    backgroundColor: Colors.white.withOpacity(0.08),
                    valueColor: const AlwaysStoppedAnimation(_primary),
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
        color: active ? _surface2 : _surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: active
              ? _primary.withOpacity(0.5)
              : highlighted
                  ? _primary.withOpacity(0.22)
                  : _border,
          width: active ? 1.2 : 1,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: active ? _primary : Colors.white.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: active ? _primary : _border),
                ),
                child: Icon(
                  Icons.memory_rounded,
                  color: active ? _bg : _silver,
                  size: 19,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          model.name,
                          style: const TextStyle(
                            color: _text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (active)
                          _pill('En uso', _success)
                        else if (highlighted)
                          _pill('Recomendado', _silver),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      model.description,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        height: 1.38,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (installed)
                IconButton(
                  tooltip: 'Eliminar modelo',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: _muted,
                    size: 19,
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _confirmDelete(model),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _metric('Peso', model.sizeLabel),
              _metric('RAM', '${model.minRamMb} MB'),
              _metric('Velocidad', '~${model.estimatedSpeedTokPerSec} t/s'),
              _metric('Ajuste', fit, valueColor: fitColor),
            ],
          ),
          const SizedBox(height: 14),
          _action(model, installed, active, dl),
        ],
      ),
    );
  }

  Widget _pill(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withOpacity(0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _metric(String label, String value, {Color? valueColor}) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: _muted,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: valueColor ?? _silver,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _action(
    ModelInfo model,
    bool installed,
    bool active,
    DownloadEvent? dl,
  ) {
    if (dl?.status == 'downloading' || dl?.status == 'paused') {
      return Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: dl!.progress > 0 ? dl.progress : null,
                minHeight: 6,
                backgroundColor: Colors.white.withOpacity(0.08),
                valueColor: const AlwaysStoppedAnimation(_primary),
              ),
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: () => widget.manager.cancel(model.id),
            style: TextButton.styleFrom(
              foregroundColor: _danger,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Cancelar',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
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
            style: const TextStyle(color: _danger, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Reintentar'),
              onPressed: () => widget.manager.install(model),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: _bg,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (installed) {
      if (active) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_rounded, color: _success, size: 16),
              SizedBox(width: 7),
              Text(
                'Activo en este dispositivo',
                style: TextStyle(
                  color: _text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      }
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.play_arrow_rounded, size: 18),
          label: const Text('Usar este modelo'),
          onPressed: () async {
            await widget.manager.setActive(model.id);
            if (mounted) setState(() {});
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: _text,
            side: BorderSide(color: _primary.withOpacity(0.28)),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        icon: const Icon(Icons.download_rounded, size: 17),
        label: const Text('Instalar'),
        onPressed: () => widget.manager.install(model),
        style: ElevatedButton.styleFrom(
          backgroundColor: _primary,
          foregroundColor: _bg,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
    );
  }
}
