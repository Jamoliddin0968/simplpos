import 'dart:async';

import 'package:flutter/material.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

class DesktopCatalog extends StatefulWidget {
  const DesktopCatalog({
    super.key,
    required this.api,
    required this.onProduct,
    required this.enabled,
  });

  final PosApi api;
  final ValueChanged<Json> onProduct;
  final bool enabled;

  @override
  State<DesktopCatalog> createState() => _DesktopCatalogState();
}

class _DesktopCatalogState extends State<DesktopCatalog> {
  late Future<List<Json>> categories = widget.api.list('categories/');
  late var products = widget.api.searchProductPage('');
  int page = 1;
  final scroll = ScrollController();
  Object? category;
  String query = '';
  Timer? debounce;

  @override
  void dispose() {
    debounce?.cancel();
    scroll.dispose();
    super.dispose();
  }

  void refresh({int nextPage = 1}) {
    debounce?.cancel();
    setState(() {
      page = nextPage;
      products = widget.api.searchProductPage(
        query,
        category: category,
        page: page,
      );
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 600 ? 4 : 3;
      final grid = SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 20,
        mainAxisSpacing: 20,
        mainAxisExtent: box.maxWidth >= 600 ? 146 : 120,
      );
      return Scrollbar(
        controller: scroll,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            FutureBuilder(
              future: categories,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return SliverToBoxAdapter(
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        categories = widget.api.list('categories/');
                      }),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Toifalarni qayta yuklash'),
                    ),
                  );
                }
                final available = snapshot.data ?? [];
                if (available.isEmpty) {
                  return const SliverToBoxAdapter(child: SizedBox.shrink());
                }
                final items = <Json?>[null, ...available];
                return SliverGrid.builder(
                  gridDelegate: grid,
                  itemCount: items.length,
                  itemBuilder: (context, index) => _categoryCard(items[index]),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    input(
                      hint: 'Nomi, artikul yoki PLU',
                      icon: Icons.search,
                      enabled: widget.enabled,
                      change: (value) {
                        query = value.trim();
                        debounce?.cancel();
                        debounce = Timer(
                          const Duration(milliseconds: 250),
                          refresh,
                        );
                      },
                      submit: (_) => refresh(),
                    ),
                  ],
                ),
              ),
            ),
            FutureBuilder(
              future: products,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return SliverToBoxAdapter(
                    child: Center(
                      child: OutlinedButton.icon(
                        onPressed: refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Tovarlarni qayta yuklash'),
                      ),
                    ),
                  );
                }
                final items = snapshot.data?.items ?? [];
                if (items.isEmpty) {
                  return const SliverToBoxAdapter(
                    child: Center(child: Text('Tovar topilmadi')),
                  );
                }
                return SliverGrid.builder(
                  gridDelegate: grid,
                  itemCount: items.length,
                  itemBuilder: (context, index) => _productCard(items[index]),
                );
              },
            ),
            FutureBuilder(
              future: products,
              builder: (context, snapshot) {
                final ready =
                    snapshot.connectionState == ConnectionState.done &&
                    !snapshot.hasError;
                final hasNext = snapshot.data?.hasNext == true;
                if (!ready || page == 1 && !hasNext) {
                  return const SliverToBoxAdapter(child: SizedBox.shrink());
                }
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Oldingi sahifa',
                          onPressed: page > 1
                              ? () => refresh(nextPage: page - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text('$page'),
                        IconButton(
                          tooltip: 'Keyingi sahifa',
                          onPressed: hasNext
                              ? () => refresh(nextPage: page + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    },
  );

  Widget _categoryCard(Json? item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = category == item?['id'];
    return Semantics(
      selected: active,
      button: true,
      child: _tile(
        color: active ? colors.primary : colors.surfaceContainerLow,
        onTap: widget.enabled
            ? () {
                category = item?['id'];
                refresh();
              }
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Icon(
                item == null
                    ? Icons.grid_view_rounded
                    : Icons.category_outlined,
                color: active ? colors.onPrimary : colors.primary,
                size: 30,
              ),
            ),
            Text(
              item == null ? 'Barchasi' : '${item['name']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                color: active ? colors.onPrimary : colors.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _productCard(Json item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      child: _tile(
        color: colors.surfaceContainerLow,
        onTap: widget.enabled ? () => widget.onProduct(item) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item['category_name'] case final String name)
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                '${item['name']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text('${money(item['retail_price'])} so‘m'),
            Align(
              alignment: Alignment.centerRight,
              child: Icon(Icons.add_circle, size: 22, color: colors.primary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile({
    required Color color,
    required VoidCallback? onTap,
    required Widget child,
  }) => Material(
    color: color,
    borderRadius: BorderRadius.circular(10),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    ),
  );
}
