import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../data/remote/catalog_repository.dart';
import '../../domain/catalog.dart';
import '../../shared/widgets/brand_mark.dart';
import '../../shared/widgets/catalog_widgets.dart';

class CatalogHome extends StatefulWidget {
  const CatalogHome({required this.services, super.key});
  final AppServices services;
  @override
  State<CatalogHome> createState() => _CatalogHomeState();
}

class _CatalogHomeState extends State<CatalogHome> {
  final _code = TextEditingController();
  List<Restaurant> _restaurants = [];
  List<String> _history = [];
  bool _busy = false, _more = false;
  int _page = 0;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load({bool next = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _readHistory();
      final page = next ? _page + 1 : 0;
      final data = await widget.services.repository.restaurants(page: page);
      if (mounted) {
        setState(() {
          _restaurants = next ? [..._restaurants, ...data] : data;
          _page = page;
          _more = data.length == CatalogRepository.pageSize;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyError(e));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _readHistory() async {
    try {
      final history = List<String>.from(
        jsonDecode(await widget.services.cache.read('history') ?? '[]') as List,
      );
      if (mounted) setState(() => _history = history);
    } catch (_) {
      // The public catalog is still usable if its local history is unreadable.
    }
  }

  Future<void> _visit(String route, {MenuArgs? menu}) async {
    await Navigator.pushNamed(context, route, arguments: menu);
    if (mounted) await _readHistory();
  }

  void _open() {
    final code = Rules.menuCode(_code.text);
    if (code == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe um código ou link de cardápio válido.'),
        ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    _visit('/menu', menu: MenuArgs(code));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          BrandMark(),
          SizedBox(width: 10),
          Flexible(child: Text('Simples QR', overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Favoritos',
          onPressed: () => Navigator.pushNamed(context, '/favorites'),
          icon: const Icon(Icons.favorite_border),
        ),
        IconButton(
          tooltip: 'Configurações de aparência',
          onPressed: () => Navigator.pushNamed(context, '/settings'),
          icon: const Icon(Icons.contrast),
        ),
        IconButton(
          tooltip: 'Área do proprietário',
          onPressed: () => Navigator.pushNamed(context, '/owner'),
          icon: const Icon(Icons.storefront_outlined),
        ),
      ],
    ),
    body: ContentWidth(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 690 ? 2 : 1;
          final rows = (_restaurants.length + columns - 1) ~/ columns;
          return RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: rows + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ScanHero(
                        wide: columns == 2,
                        onScan: () => _visit('/scanner'),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _code,
                        onSubmitted: (_) => _open(),
                        textInputAction: TextInputAction.go,
                        decoration: InputDecoration(
                          labelText: 'Código ou link do cardápio',
                          prefixIcon: const Icon(Icons.link),
                          suffixIcon: IconButton(
                            tooltip: 'Abrir cardápio',
                            onPressed: _open,
                            icon: const Icon(Icons.arrow_forward),
                          ),
                        ),
                      ),
                      if (_history.isNotEmpty) ...[
                        const SectionTitle('Vistos recentemente'),
                        SizedBox(
                          height: 56,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _history.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, i) => ActionChip(
                              label: Text(_recentName(_history[i])),
                              avatar: const Icon(Icons.history),
                              onPressed: () =>
                                  _visit('/menu', menu: MenuArgs(_history[i])),
                            ),
                          ),
                        ),
                      ],
                      const SectionTitle('Cardápios publicados'),
                      if (_error != null) ...[
                        Notice(_error!, error: true),
                        TextButton(
                          onPressed: _busy ? null : _load,
                          child: const Text('Tentar novamente'),
                        ),
                      ],
                      if (_busy) const LinearProgressIndicator(),
                      if (!_busy && _restaurants.isEmpty && _error == null)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const EmptyState(
                              'Nenhum cardápio publicado ainda.',
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  Navigator.pushNamed(context, '/owner'),
                              icon: const Icon(Icons.storefront_outlined),
                              label: const Text('Área do proprietário'),
                            ),
                          ],
                        ),
                    ],
                  );
                }
                if (index > rows) {
                  return _more
                      ? LoadMore(
                          busy: _busy,
                          onPressed: () => _load(next: true),
                        )
                      : const SizedBox(height: 24);
                }
                final first = (index - 1) * columns;
                Widget card(int i) => RestaurantTile(
                  restaurant: _restaurants[i],
                  onTap: () =>
                      _visit('/menu', menu: MenuArgs(_restaurants[i].slug)),
                );
                if (columns == 1) return card(first);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: card(first)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: first + 1 < _restaurants.length
                          ? card(first + 1)
                          : const SizedBox.shrink(),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    ),
  );

  String _recentName(String slug) {
    for (final restaurant in _restaurants) {
      if (restaurant.slug == slug) return restaurant.name;
    }
    return slug;
  }
}

class _ScanHero extends StatelessWidget {
  const _ScanHero({required this.wide, required this.onScan});

  final bool wide;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const foreground = Color(0xFFFFF5E9);
    return Container(
      padding: EdgeInsets.all(wide ? 32 : 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF542219), Color(0xFF902F1D)],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Abra o cardápio da sua mesa',
                  style:
                      (wide
                              ? theme.textTheme.headlineLarge
                              : theme.textTheme.headlineMedium)
                          ?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w800,
                          ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Aponte a câmera para o QR code do restaurante.',
                  style: TextStyle(color: foreground),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: foreground,
                    foregroundColor: const Color(0xFF702919),
                  ),
                  onPressed: onScan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Ler QR code'),
                ),
              ],
            ),
          ),
          if (wide) ...[
            const SizedBox(width: 40),
            ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: Colors.white24),
                ),
                child: const BrandMark(size: 108),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
