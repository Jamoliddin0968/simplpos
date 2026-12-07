import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';

Future<void> showMobileProductPriceHistory(
  BuildContext context,
  Cashier session,
  int productId,
  String productName,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileProductPriceHistory(
      session: session,
      productId: productId,
      productName: productName,
    ),
  ),
);

class MobileProductPriceHistory extends StatefulWidget {
  const MobileProductPriceHistory({
    super.key,
    required this.session,
    required this.productId,
    required this.productName,
  });

  final Cashier session;
  final int productId;
  final String productName;

  @override
  State<MobileProductPriceHistory> createState() =>
      _MobileProductPriceHistoryState();
}

class _MobileProductPriceHistoryState extends State<MobileProductPriceHistory> {
  int page = 1;
  late Future<Object?> history = load();

  Future<Object?> load() => widget.session.api.get(
    'products/${widget.productId}/price_history/',
    {'page': page, 'page_size': 50},
  );

  void reload([int? selectedPage]) {
    setState(() {
      page = selectedPage ?? page;
      history = load();
    });
  }

  String price(Object? value) => value == null ? '—' : '${money(value)} so‘m';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Narxlar tarixi')),
    body: !widget.session.can('product.view')
        ? const Center(child: Text('Tovarni ko‘rishga ruxsat yo‘q.'))
        : SafeArea(
            child: FutureBuilder<Object?>(
              future: history,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${snapshot.error}',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: reload,
                            child: const Text('Qayta urinish'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final entries = rows(snapshot.data);
                final hasNext = map(snapshot.data)['next'] != null;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        widget.productName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Expanded(
                      child: entries.isEmpty
                          ? const Center(child: Text('Narxlar tarixi yo‘q'))
                          : ListView.separated(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              itemCount: entries.length,
                              separatorBuilder: (_, _) => const Divider(),
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${entry['package_name']} · ${entry['price_type_name']}',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${price(entry['old_price'])} → ${price(entry['new_price'])}',
                                      ),
                                      Text(
                                        'Minimal miqdor · ${quantity(number(entry['min_quantity']))}',
                                      ),
                                      Text(timeText(entry['created_at'])),
                                      if (entry['changed_by_name'] != null)
                                        Text('${entry['changed_by_name']}'),
                                      if ('${entry['reason'] ?? ''}'
                                          .trim()
                                          .isNotEmpty)
                                        Text('${entry['reason']}'),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: page > 1
                                  ? () => reload(page - 1)
                                  : null,
                              child: const Text('Oldingi'),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '$page-sahifa',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Expanded(
                            child: TextButton(
                              onPressed: hasNext
                                  ? () => reload(page + 1)
                                  : null,
                              child: const Text('Keyingi'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
  );
}
