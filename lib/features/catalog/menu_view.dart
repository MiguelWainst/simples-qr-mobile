import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/catalog_widgets.dart';
import '../../shared/widgets/menu_header.dart';
import 'catalog_view_model.dart';

class MenuView extends StatefulWidget {
  const MenuView({required this.services, required this.slug, super.key});
  final AppServices services;
  final String slug;
  @override
  State<MenuView> createState() => _MenuViewState();
}

class _MenuViewState extends State<MenuView> {
  final _search = TextEditingController();
  CatalogViewModel? _model;
  @override
  void initState() {
    super.initState();
    if (widget.services.client != null) {
      _model = CatalogViewModel(
        widget.services.repository,
        widget.services.cache,
        widget.slug,
      )..load();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _model?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = _model;
    if (m == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cardápio')),
        body: const EmptyState(
          'Conecte o aplicativo ao Supabase para consultar este cardápio.',
        ),
      );
    }
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) => Theme(
        data: AppTheme.build(
          Theme.of(context).brightness,
          menuAccent: m.restaurant?.menuAccent,
        ),
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Cardápio'),
            actions: [
              IconButton(
                tooltip: 'Atualizar',
                onPressed: m.busy ? null : () => m.load(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: ContentWidth(
            child: RefreshIndicator(
              onRefresh: m.load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (m.restaurant case final restaurant?) ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      sliver: SliverToBoxAdapter(
                        child: MenuHeader(
                          title: restaurant.displayTitle,
                          description: restaurant.description,
                          coverUrl: restaurant.imageUrl,
                          logoUrl: restaurant.logoUrl,
                        ),
                      ),
                    ),
                    PinnedHeaderSliver(
                      child: _MenuFilters(controller: _search, model: m),
                    ),
                  ],
                  if (m.busy)
                    const SliverToBoxAdapter(child: LinearProgressIndicator()),
                  if (m.offline ||
                      m.cacheWarning != null ||
                      m.error != null ||
                      (!m.busy && m.products.isEmpty))
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(child: _MenuStatus(model: m)),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    sliver: SliverList.builder(
                      itemCount: m.products.length,
                      itemBuilder: (context, index) {
                        final product = m.products[index];
                        return ProductTile(
                          key: ValueKey(product.id),
                          product: product,
                          onTap: () => Navigator.pushNamed(
                            context,
                            '/product',
                            arguments: ProductArgs(
                              product,
                              offline: m.offline,
                              menuAccent: m.restaurant?.menuAccent,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: m.more
                        ? LoadMore(
                            busy: m.busy,
                            onPressed: () => m.load(next: true),
                          )
                        : const SizedBox(height: 24),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuFilters extends StatelessWidget {
  const _MenuFilters({required this.controller, required this.model});

  final TextEditingController controller;
  final CatalogViewModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SearchField(
              controller: controller,
              onChanged: model.setSearch,
            ),
          ),
          if (model.categories.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(
                children: [
                  for (final category in [null, ...model.categories])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(category?.name ?? 'Todos'),
                        selected: model.category == category?.id,
                        onSelected: (_) {
                          FocusScope.of(context).unfocus();
                          model.setCategory(category?.id);
                        },
                      ),
                    ),
                ],
              ),
            ),
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
        ],
      ),
    );
  }
}

class _MenuStatus extends StatelessWidget {
  const _MenuStatus({required this.model});

  final CatalogViewModel model;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (model.offline)
        const Notice('Você está offline. Exibindo o cardápio salvo.'),
      if (model.cacheWarning != null) Notice(model.cacheWarning!),
      if (model.error != null) ...[
        Notice(model.error!, error: true),
        Center(
          child: TextButton(
            onPressed: model.load,
            child: const Text('Tentar novamente'),
          ),
        ),
      ] else if (!model.busy && model.products.isEmpty)
        EmptyState(
          model.search.isNotEmpty || model.category != null
              ? 'Nenhum produto encontrado. Tente outra busca ou categoria.'
              : 'O restaurante ainda não publicou produtos.',
        ),
    ],
  );
}
