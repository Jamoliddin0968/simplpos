import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'mobile_product_price_history.dart';

class StoreOperations {
  const StoreOperations(this.session);
  final Cashier session;

  Future<Json?> _pick(
    BuildContext context,
    String title,
    String endpoint,
    String field, {
    Json filters = const {},
  }) => showDialog<Json>(
    context: context,
    builder: (dialog) => WorkDialog(
      title: Text(title),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Bekor'),
        ),
      ],
      content: SizedBox(
        width: 400,
        height: 320,
        child: SearchResults(
          search: (value) async => rows(
            await session.api.get(endpoint, {
              ...filters,
              'search': value,
              'page_size': 50,
            }),
          ),
          label: (row) => '${row[field] ?? '#${row['id']}'}',
          hint: 'Qidirish',
          onPick: (row) => Navigator.pop(dialog, row),
        ),
      ),
    ),
  );

  Widget _choice<T>(
    String label,
    T? value,
    Map<T, String> options,
    ValueChanged<T?>? change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: DropdownButtonFormField<T>(
      initialValue: options.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: change,
    ),
  );

  Widget _field(
    String label,
    String? initial,
    bool disabled,
    ValueChanged<String> change, {
    bool numeric = false,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextFormField(
      key: ValueKey('$label:$initial'),
      initialValue: initial,
      maxLines: lines,
      enabled: !disabled,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(labelText: label),
      onChanged: change,
    ),
  );

  String _decimal(String value, int places, {bool positive = false}) {
    final normalized = value.trim().replaceAll(',', '.');
    final pattern = RegExp(
      r'^\d+(\.\d{1,'
      '$places'
      r'})?$',
    );
    if (!pattern.hasMatch(normalized) ||
        (positive && number(normalized) <= 0)) {
      throw const PosError('Sonni to‘g‘ri kiriting.');
    }
    return normalized;
  }

  Future<Json?> _productPackage(
    BuildContext context,
    Json? original,
    List<Json> priceTypes,
    bool canPrice,
  ) async {
    final isBase = original?['is_base'] == true;
    var name = '${original?['name'] ?? ''}';
    var ratio = '${original?['ratio'] ?? '1'}';
    var ikpu = '${original?['ikpu_package_code'] ?? ''}';
    var active = original?['is_active'] != false;
    var barcodes = List<String>.from(
      original?['barcodes'] as List? ?? [],
    ).join('\n');
    final prices = rows(
      original?['prices'],
    ).map((price) => Map<String, dynamic>.from(price)).toList();
    return formDialog<Json>(
      context,
      title: original == null ? 'Yangi qadoq' : 'Qadoqni tahrirlash',
      content: (update, disabled, _) => Column(
        children: [
          _field('Qadoq nomi', name, disabled, (value) => name = value),
          _field(
            'Asosiy birlikdagi miqdor',
            ratio,
            disabled || isBase,
            (value) => ratio = value,
            numeric: true,
          ),
          _field(
            'Shtrix-kodlar (har qatorda bitta)',
            barcodes,
            disabled,
            (value) => barcodes = value,
            lines: 3,
          ),
          _field('Qadoq IKPU kodi', ikpu, disabled, (value) => ikpu = value),
          SwitchListTile(
            title: const Text('Faol qadoq'),
            value: active,
            onChanged: disabled
                ? null
                : (value) {
                    active = value;
                    update();
                  },
          ),
          for (final price in prices)
            Padding(
              key: ObjectKey(price),
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  if (canPrice)
                    _choice<int>(
                      'Narx turi',
                      price['price_type'] as int?,
                      {
                        for (final type in priceTypes)
                          type['id'] as int: '${type['name'] ?? type['id']}',
                      },
                      disabled
                          ? null
                          : (value) {
                              price['price_type'] = value;
                              update();
                            },
                    ),
                  if (!canPrice) Text('${price['price_type_name'] ?? 'Narx'}'),
                  _field(
                    'Minimal miqdor',
                    '${price['min_quantity'] ?? '1'}',
                    disabled || !canPrice,
                    (value) => price['min_quantity'] = value,
                    numeric: true,
                  ),
                  _field(
                    'Narx',
                    '${price['price'] ?? ''}',
                    disabled || !canPrice,
                    (value) => price['price'] = value,
                    numeric: true,
                  ),
                  if (canPrice)
                    TextButton(
                      onPressed: disabled
                          ? null
                          : () {
                              prices.remove(price);
                              update();
                            },
                      child: const Text('Narxni olib tashlash'),
                    ),
                ],
              ),
            ),
          if (canPrice && priceTypes.isNotEmpty)
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () {
                      prices.add({
                        'price_type': priceTypes.first['id'],
                        'min_quantity': '1',
                        'price': '',
                      });
                      update();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Narx qo‘shish'),
            ),
        ],
      ),
      save: () async {
        if (name.trim().isEmpty) throw const PosError('Qadoq nomini kiriting.');
        final checkedPrices = <Json>[];
        final priceKeys = <String>{};
        for (final price in prices) {
          final type = price['price_type'];
          if (type == null) throw const PosError('Narx turini tanlang.');
          final min = _decimal(
            '${price['min_quantity'] ?? '1'}',
            3,
            positive: true,
          );
          if (!priceKeys.add('$type:${number(min).toStringAsFixed(3)}')) {
            throw const PosError('Narx turi va minimal miqdor takrorlangan.');
          }
          checkedPrices.add({
            'price_type': type,
            'min_quantity': min,
            'price': _decimal('${price['price']}', 2),
          });
        }
        final codes = barcodes
            .split(RegExp(r'[\n,;]+'))
            .map((code) => code.trim())
            .where((code) => code.isNotEmpty)
            .toList();
        if (codes.length != codes.toSet().length) {
          throw const PosError('Shtrix-kodlar takrorlangan.');
        }
        return {
          if (original?['id'] != null) 'id': original!['id'],
          'name': name.trim(),
          'ratio': isBase ? '1.000' : _decimal(ratio, 3, positive: true),
          'is_base': isBase,
          'is_active': active,
          'ikpu_package_code': ikpu.trim(),
          'barcodes': codes,
          if (canPrice) 'prices': checkedPrices,
        };
      },
    );
  }

  Future<void> product(BuildContext context, Json? row) async {
    final data = row == null
        ? <String, dynamic>{}
        : map(await session.api.get('products/${row['id']}/'));
    final units = await session.api.list('units/');
    final canPrice = row == null || session.can('price.change');
    final priceTypes = canPrice
        ? await session.api.list('price-types/')
        : <Json>[];
    final defaultType = priceTypes
        .where((type) => type['is_default'] == true)
        .firstOrNull?['id'];
    final packages = rows(data['packages']);
    var base = packages
        .where((package) => package['is_base'] == true)
        .firstOrNull;
    var prices = rows(base?['prices']);
    var retail = prices
        .where((price) => price['price_type'] == defaultType)
        .reduceOrNull(
          (first, second) =>
              number(first['min_quantity']) <= number(second['min_quantity'])
              ? first
              : second,
        );
    var unit = (data['unit'] ?? units.firstOrNull?['id']) as int?;
    var category = data['category'];
    var categoryName = '${data['category_name'] ?? ''}';
    var sku = '${data['sku'] ?? ''}';
    var description = '${data['description'] ?? ''}';
    var ikpu = '${data['ikpu_code'] ?? ''}';
    var minStock = '${data['min_stock'] ?? '0'}';
    var vat = '${data['vat_percent'] ?? '0'}';
    var plu = '${data['plu_code'] ?? ''}';
    var weighted = data['is_weighted'] == true;
    var expiry = data['track_expiry'] == true;
    var marking = data['requires_marking'] == true;
    var active = data['is_active'] != false;
    var packagesChanged = false;
    final extraPackages = packages
        .where((package) => package['is_base'] != true)
        .map((package) => Map<String, dynamic>.from(package))
        .toList();
    final extraCodes = List<String>.from(
      base?['barcodes'] as List? ?? [],
    ).skip(1).toList();
    var name = '${data['name'] ?? ''}';
    final codes = List<String>.from(base?['barcodes'] as List? ?? []);
    var barcode = codes.firstOrNull ?? '';
    var price = '${retail?['price'] ?? ''}';
    var initialPrice = price;
    var baseFieldsVersion = 0;
    if (!context.mounted) return;
    await formDialog<bool>(
      context,
      title: row == null ? 'Yangi tovar' : 'Tovarni tahrirlash',
      content: (update, disabled, _) => Column(
        children: [
          _field('Nomi', name, disabled, (value) => name = value),
          _choice<int>(
            'Birlik',
            unit,
            {for (final row in units) row['id'] as int: '${row['name']}'},
            disabled
                ? null
                : (value) {
                    unit = value;
                    update();
                  },
          ),
          KeyedSubtree(
            key: ValueKey('barcode-$baseFieldsVersion'),
            child: _field(
              'Asosiy shtrix-kod',
              barcode,
              disabled,
              (value) => barcode = value,
            ),
          ),
          if (defaultType != null && canPrice)
            KeyedSubtree(
              key: ValueKey('price-$baseFieldsVersion'),
              child: _field(
                'Chakana narx',
                price,
                disabled,
                (value) => price = value,
                numeric: true,
              ),
            ),
          if (row != null && session.can('product.view'))
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () => showMobileProductPriceHistory(
                      context,
                      session,
                      row['id'] as int,
                      name,
                    ),
              icon: const Icon(Icons.history),
              label: const Text('Narxlar tarixi'),
            ),
          ExpansionTile(
            title: const Text('Asosiy ma’lumotlar'),
            children: [
              _field('SKU / artikul', sku, disabled, (value) => sku = value),
              ListTile(
                title: const Text('Toifa'),
                subtitle: Text(
                  categoryName.isEmpty ? 'Tanlanmagan' : categoryName,
                ),
                trailing: category == null
                    ? const Icon(Icons.chevron_right)
                    : IconButton(
                        tooltip: 'Toifani olib tashlash',
                        onPressed: disabled
                            ? null
                            : () {
                                category = null;
                                categoryName = '';
                                update();
                              },
                        icon: const Icon(Icons.clear),
                      ),
                onTap: disabled
                    ? null
                    : () async {
                        final picked = await _pick(
                          context,
                          'Toifani tanlash',
                          'categories/',
                          'name',
                        );
                        if (picked == null || !context.mounted) return;
                        category = picked['id'];
                        categoryName = '${picked['name']}';
                        update();
                      },
              ),
              _field(
                'Tavsif',
                description,
                disabled,
                (value) => description = value,
                lines: 3,
              ),
              SwitchListTile(
                title: const Text('Faol tovar'),
                value: active,
                onChanged: disabled
                    ? null
                    : (value) {
                        active = value;
                        update();
                      },
              ),
            ],
          ),
          ExpansionTile(
            title: const Text('Hisob va soliq'),
            children: [
              _field(
                'Minimal qoldiq',
                minStock,
                disabled,
                (value) => minStock = value,
                numeric: true,
              ),
              _field(
                'QQS foizi',
                vat,
                disabled,
                (value) => vat = value,
                numeric: true,
              ),
              _field('IKPU kodi', ikpu, disabled, (value) => ikpu = value),
              SwitchListTile(
                title: const Text('Vaznli tovar'),
                value: weighted,
                onChanged: disabled
                    ? null
                    : (value) {
                        weighted = value;
                        update();
                      },
              ),
              _field('PLU kodi', plu, disabled, (value) => plu = value),
              SwitchListTile(
                title: const Text('Yaroqlilik muddati'),
                value: expiry,
                onChanged: disabled
                    ? null
                    : (value) {
                        expiry = value;
                        update();
                      },
              ),
              SwitchListTile(
                title: const Text('Markirovka talab qilinadi'),
                value: marking,
                onChanged: disabled
                    ? null
                    : (value) {
                        marking = value;
                        update();
                      },
              ),
            ],
          ),
          ExpansionTile(
            title: const Text('Qadoqlar va shtrix-kodlar'),
            children: [
              TextButton(
                onPressed: disabled
                    ? null
                    : () async {
                        if (price != initialPrice) {
                          toast(
                            context,
                            'Avval chakana narx o‘zgarishini saqlang.',
                          );
                          return;
                        }
                        final result = await _productPackage(
                          context,
                          {
                            ...?base,
                            'name': base?['name'] ?? 'Asosiy',
                            'ratio': '1.000',
                            'is_base': true,
                            'barcodes': [
                              if (barcode.trim().isNotEmpty) barcode.trim(),
                              ...extraCodes,
                            ],
                            'prices': prices,
                          },
                          priceTypes,
                          canPrice,
                        );
                        if (result == null || !context.mounted) return;
                        base = result;
                        prices = rows(result['prices']);
                        retail = prices
                            .where(
                              (entry) => entry['price_type'] == defaultType,
                            )
                            .reduceOrNull(
                              (first, second) =>
                                  number(first['min_quantity']) <=
                                      number(second['min_quantity'])
                                  ? first
                                  : second,
                            );
                        price = '${retail?['price'] ?? ''}';
                        initialPrice = price;
                        baseFieldsVersion++;
                        final resultCodes = List<String>.from(
                          result['barcodes'] as List? ?? [],
                        );
                        barcode = resultCodes.firstOrNull ?? '';
                        extraCodes
                          ..clear()
                          ..addAll(resultCodes.skip(1));
                        packagesChanged = true;
                        update();
                      },
                child: const Text('Asosiy qadoq va narxlar'),
              ),
              KeyedSubtree(
                key: ValueKey('extra-barcodes-$baseFieldsVersion'),
                child: _field(
                  'Qo‘shimcha asosiy shtrix-kodlar (har qatorda bitta)',
                  extraCodes.join('\n'),
                  disabled,
                  (value) {
                    extraCodes
                      ..clear()
                      ..addAll(
                        value
                            .split(RegExp(r'[\n,;]+'))
                            .map((code) => code.trim())
                            .where((code) => code.isNotEmpty),
                      );
                    packagesChanged = true;
                  },
                  lines: 3,
                ),
              ),
              for (final package in extraPackages)
                ListTile(
                  title: Text('${package['name']}'),
                  subtitle: Text(
                    '${quantity(number(package['ratio']))} ta · ${package['is_active'] == false ? 'Nofaol' : 'Faol'}',
                  ),
                  trailing: row != null && base != null
                      ? IconButton(
                          tooltip: 'Asosiy qadoq qilish',
                          icon: const Icon(Icons.star_outline),
                          onPressed: disabled
                              ? null
                              : () async {
                                  if (price != initialPrice) {
                                    toast(
                                      context,
                                      'Avval chakana narx o‘zgarishini saqlang.',
                                    );
                                    return;
                                  }
                                  final accepted = await confirm(
                                    context,
                                    '${package['name']} asosiy qadoq bo‘ladi. Nisbati 1 qilinadi.',
                                    'Tasdiqlash',
                                  );
                                  if (!context.mounted || !accepted) return;
                                  final previous = {
                                    ...base!,
                                    'is_base': false,
                                    'barcodes': [
                                      if (barcode.trim().isNotEmpty)
                                        barcode.trim(),
                                      ...extraCodes,
                                    ],
                                    'prices': prices,
                                  };
                                  extraPackages[extraPackages.indexOf(
                                        package,
                                      )] =
                                      previous;
                                  base = {
                                    ...package,
                                    'is_base': true,
                                    'ratio': '1.000',
                                  };
                                  prices = rows(base?['prices']);
                                  retail = prices
                                      .where(
                                        (entry) =>
                                            entry['price_type'] == defaultType,
                                      )
                                      .reduceOrNull(
                                        (first, second) =>
                                            number(first['min_quantity']) <=
                                                number(second['min_quantity'])
                                            ? first
                                            : second,
                                      );
                                  initialPrice = price =
                                      '${retail?['price'] ?? ''}';
                                  final activeCodes = List<String>.from(
                                    base?['barcodes'] as List? ?? [],
                                  );
                                  barcode = activeCodes.firstOrNull ?? '';
                                  extraCodes
                                    ..clear()
                                    ..addAll(activeCodes.skip(1));
                                  packagesChanged = true;
                                  baseFieldsVersion++;
                                  update();
                                },
                        )
                      : null,
                  onTap: disabled
                      ? null
                      : () async {
                          final result = await _productPackage(
                            context,
                            package,
                            priceTypes,
                            canPrice,
                          );
                          if (result == null || !context.mounted) return;
                          package
                            ..clear()
                            ..addAll(result);
                          packagesChanged = true;
                          update();
                        },
                ),
              TextButton.icon(
                onPressed: disabled
                    ? null
                    : () async {
                        final result = await _productPackage(
                          context,
                          null,
                          priceTypes,
                          canPrice,
                        );
                        if (result == null || !context.mounted) return;
                        extraPackages.add(result);
                        packagesChanged = true;
                        update();
                      },
                icon: const Icon(Icons.add),
                label: const Text('Qadoq qo‘shish'),
              ),
            ],
          ),
        ],
      ),
      save: () async {
        if (name.trim().isEmpty || unit == null) {
          throw const PosError('Nom va birlikni kiriting.');
        }
        if (weighted && plu.trim().isEmpty) {
          throw const PosError('Vaznli tovar uchun PLU kodini kiriting.');
        }
        final checkedVat = _decimal(vat, 2);
        if (number(checkedVat) > 100) {
          throw const PosError('QQS foizi 100 dan oshmasligi kerak.');
        }
        final body = <String, dynamic>{
          'name': name.trim(),
          'unit': unit,
          'sku': sku.trim().isEmpty ? null : sku.trim(),
          'category': category,
          'description': description.trim(),
          'ikpu_code': ikpu.trim(),
          'min_stock': _decimal(minStock, 3),
          'vat_percent': checkedVat,
          'plu_code': plu.trim().isEmpty ? null : plu.trim(),
          'is_weighted': weighted,
          'track_expiry': expiry,
          'requires_marking': marking,
          'is_active': active,
        };
        if (row == null ||
            barcode.trim() != (codes.firstOrNull ?? '') ||
            price != initialPrice ||
            packagesChanged) {
          final rest = extraCodes.where((code) => code != barcode.trim());
          final basePackage = <String, dynamic>{
            ...?base,
            'name': base?['name'] ?? 'Asosiy',
            'ratio': '1.000',
            'is_base': true,
            'barcodes': [
              if (barcode.trim().isNotEmpty) barcode.trim(),
              ...rest,
            ],
          };
          if (price != initialPrice) {
            final changed = _decimal(price, 2);
            basePackage['prices'] = [
              for (final entry in prices)
                if (!identical(entry, retail)) entry,
              {
                'price_type': defaultType,
                'min_quantity': retail?['min_quantity'] ?? '1.000',
                'price': changed,
              },
            ];
          }
          body['packages'] = [basePackage, ...extraPackages];
        }
        if (body['packages'] != null) {
          final allCodes = rows(body['packages'])
              .expand(
                (package) =>
                    List<String>.from(package['barcodes'] as List? ?? []),
              )
              .toList();
          if (allCodes.length != allCodes.toSet().length) {
            throw const PosError('Shtrix-kodlar takrorlanmasligi kerak.');
          }
        }
        if (row == null) {
          await session.api.post('products/', body);
        } else {
          await session.api.request(
            'PATCH',
            'products/${row['id']}/',
            body: body,
          );
        }
        return true;
      },
    );
  }

  Future<void> purchase(BuildContext context, Json? row) async {
    if (row != null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => _PurchaseDetail(session, row)),
      );
      return;
    }
    final supplier = await _pick(
      context,
      'Ta’minotchini tanlang',
      'suppliers/',
      'name',
    );
    if (supplier == null || !context.mounted) return;
    await _editPurchase(context, {
      'supplier': supplier['id'],
      'supplier_name': supplier['name'],
      'items': <Json>[],
    });
  }

  Future<void> _editPurchase(BuildContext context, Json data) async {
    var supplier = data['supplier'] as int?;
    var supplierName = '${data['supplier_name'] ?? ''}';
    var invoice = '${data['invoice_number'] ?? ''}';
    var invoiceDate = DateTime.tryParse('${data['invoice_date'] ?? ''}');
    var note = '${data['note'] ?? ''}';
    var creationUncertain = false;
    final lines = rows(
      data['items'],
    ).map((row) => <String, dynamic>{...row}).toList();
    await formDialog<bool>(
      context,
      title: data['id'] == null ? 'Yangi kirim' : 'Kirimni tahrirlash',
      content: (update, disabled, _) => Builder(
        builder: (dialog) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: disabled
                  ? null
                  : () async {
                      final chosen = await _pick(
                        dialog,
                        'Ta’minotchini tanlang',
                        'suppliers/',
                        'name',
                      );
                      if (!dialog.mounted || chosen == null) return;
                      supplier = chosen['id'] as int;
                      supplierName = '${chosen['name']}';
                      update();
                    },
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(supplierName),
            ),
            const SizedBox(height: 8),
            _field(
              'Faktura raqami',
              invoice,
              disabled,
              (value) => invoice = value,
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: disabled
                        ? null
                        : () async {
                            final value = await showDatePicker(
                              context: dialog,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                              initialDate: invoiceDate ?? DateTime.now(),
                            );
                            if (!dialog.mounted || value == null) return;
                            invoiceDate = value;
                            update();
                          },
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      invoiceDate == null
                          ? 'Faktura sanasi'
                          : isoDate(invoiceDate!),
                    ),
                  ),
                ),
                if (invoiceDate != null)
                  IconButton(
                    tooltip: 'Sanani tozalash',
                    onPressed: disabled
                        ? null
                        : () {
                            invoiceDate = null;
                            update();
                          },
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _field('Izoh', note, disabled, (value) => note = value, lines: 2),
            for (var index = 0; index < lines.length; index++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${lines[index]['display'] ?? lines[index]['product_name']}',
                ),
                subtitle: Text(
                  '${quantity(number(lines[index]['quantity']))} × ${money(lines[index]['cost_price'])} so‘m',
                ),
                onTap: disabled
                    ? null
                    : () async {
                        final edited = await _purchaseLine(
                          dialog,
                          initial: lines[index],
                        );
                        if (!dialog.mounted || edited == null) return;
                        lines[index] = edited;
                        update();
                      },
                trailing: IconButton(
                  tooltip: 'Qatorni o‘chirish',
                  onPressed: disabled
                      ? null
                      : () {
                          lines.removeAt(index);
                          update();
                        },
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            OutlinedButton.icon(
              onPressed: disabled
                  ? null
                  : () async {
                      final line = await _purchaseLine(dialog);
                      if (!dialog.mounted || line == null) return;
                      lines.add(line);
                      update();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Tovar qo‘shish'),
            ),
            const SizedBox(height: 8),
            Text(
              'Jami: ${money(lines.fold<num>(0, (sum, line) => sum + number(line['quantity']) * number(line['cost_price'])))} so‘m',
            ),
          ],
        ),
      ),
      submitLabel: 'Qoralama saqlash',
      save: () async {
        if (creationUncertain) {
          throw const PosError(
            'Kirim javobi kelmadi. Qayta yaratishdan oldin kirimlar ro‘yxatini tekshiring.',
          );
        }
        if (supplier == null || lines.isEmpty) {
          throw const PosError('Ta’minotchi va kamida bitta tovarni kiriting.');
        }
        final body = <String, dynamic>{
          'supplier': supplier,
          'invoice_number': invoice.trim(),
          'invoice_date': invoiceDate == null ? null : isoDate(invoiceDate!),
          'note': note.trim(),
          'items': [
            for (final line in lines)
              {
                'product': line['product'],
                'package': line['package'],
                'quantity': line['quantity'],
                'cost_price': line['cost_price'],
                'batch_number': line['batch_number'] ?? '',
                'expiry_date': line['expiry_date'],
                'new_retail_price': line['new_retail_price'],
              },
          ],
        };
        if (data['id'] == null) {
          try {
            await session.api.post('purchases/', body);
          } catch (error) {
            creationUncertain =
                error is! PosError ||
                error.status == null ||
                error.status! >= 500;
            if (creationUncertain) {
              throw const PosError(
                'Kirim javobi kelmadi. Qayta yaratishdan oldin kirimlar ro‘yxatini tekshiring.',
              );
            }
            rethrow;
          }
        } else {
          await session.api.request(
            'PATCH',
            'purchases/${data['id']}/',
            body: body,
          );
        }
        return true;
      },
    );
  }

  Future<Json?> _purchaseLine(BuildContext context, {Json? initial}) async {
    final product = initial == null
        ? await _pick(
            context,
            'Tovarni tanlang',
            'products/',
            'name',
            filters: {'is_active': true},
          )
        : {
            'id': initial['product'],
            'name': initial['product_name'] ?? initial['display'],
          };
    if (product == null || !context.mounted) return null;
    final data = map(await session.api.get('products/${product['id']}/'));
    final packages = rows(data['packages']).where(
      (row) => row['is_active'] == true || row['id'] == initial?['package'],
    );
    var package =
        initial?['package'] as int? ??
        (packages.where((row) => row['is_base'] == true).firstOrNull ??
                packages.firstOrNull)?['id']
            as int?;
    var count = '${initial?['quantity'] ?? ''}';
    var cost = '${initial?['cost_price'] ?? ''}';
    var retail = '${initial?['new_retail_price'] ?? ''}';
    var batchNumber = '${initial?['batch_number'] ?? ''}';
    DateTime? expiry = DateTime.tryParse('${initial?['expiry_date'] ?? ''}');
    if (!context.mounted) return null;
    return formDialog<Json>(
      context,
      title: '${product['name']}',
      content: (update, disabled, _) => Builder(
        builder: (dialog) => Column(
          children: [
            _choice<int>(
              'Qadoq',
              package,
              {for (final row in packages) row['id'] as int: '${row['name']}'},
              disabled
                  ? null
                  : (value) {
                      package = value;
                      update();
                    },
            ),
            _field('Miqdor', count, disabled, (v) => count = v, numeric: true),
            _field(
              'Birlik tannarxi',
              cost,
              disabled,
              (v) => cost = v,
              numeric: true,
            ),
            _field(
              'Yangi chakana narx',
              retail,
              disabled,
              (value) => retail = value,
              numeric: true,
            ),
            _field(
              'Partiya raqami',
              batchNumber,
              disabled,
              (v) => batchNumber = v,
            ),
            TextButton(
              onPressed: disabled
                  ? null
                  : () async {
                      final value = await showDatePicker(
                        context: dialog,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                        initialDate: expiry ?? DateTime.now(),
                      );
                      if (dialog.mounted && value != null) {
                        expiry = value;
                        update();
                      }
                    },
              child: Text(
                expiry == null ? 'Yaroqlilik muddati' : isoDate(expiry!),
              ),
            ),
          ],
        ),
      ),
      submitLabel: initial == null ? 'Qo‘shish' : 'Qatorni saqlash',
      save: () async {
        if (package == null) throw const PosError('Qadoqni tanlang.');
        if (data['track_expiry'] == true && expiry == null) {
          throw const PosError('Yaroqlilik muddatini kiriting.');
        }
        return {
          'display': data['name'],
          'product': data['id'],
          'package': package,
          'quantity': _decimal(count, 3, positive: true),
          'cost_price': _decimal(cost, 2),
          'new_retail_price': retail.trim().isEmpty
              ? null
              : _decimal(retail, 2),
          'batch_number': batchNumber.trim(),
          if (expiry != null) 'expiry_date': isoDate(expiry!),
        };
      },
    );
  }

  Future<void> writeOff(BuildContext context, Json? row) async {
    if (row != null) {
      await _writeOffDetail(context, row);
      return;
    }
    await _writeOffForm(context);
  }

  Future<void> _writeOffForm(BuildContext context, [Json? draft]) async {
    const reasons = {
      'expired': 'Muddati o‘tgan',
      'damaged': 'Buzilgan',
      'lost': 'Yo‘qolgan',
      'internal_use': 'Ichki ehtiyoj',
      'other': 'Boshqa',
    };
    var reason = '${draft?['reason'] ?? 'damaged'}';
    var note = '${draft?['note'] ?? ''}';
    await _stockDocumentForm(
      context,
      title: draft == null ? 'Hisobdan chiqarish' : 'Qoralamani tahrirlash',
      endpoint: 'write-offs/',
      documentId: draft?['id'] as int?,
      initialLines: [
        for (final line in rows(draft?['items']))
          {
            'product': line['product'],
            'batch': line['batch'],
            'quantity': line['quantity'],
            'display': '${line['product_name']} · #${line['batch']}',
          },
      ],
      fields: () => {'reason': reason, 'note': note.trim()},
      header: (update, disabled, _) => Column(
        children: [
          _choice<String>(
            'Sabab',
            reason,
            reasons,
            disabled
                ? null
                : (value) {
                    if (value != null) reason = value;
                    update();
                  },
          ),
          _field('Izoh', note, disabled, (value) => note = value),
        ],
      ),
      add: _writeOffLine,
      edit: (context, line) => _writeOffQuantity(context, line),
    );
  }

  Future<Json?> _writeOffLine(BuildContext context) async {
    final batch = await _pick(
      context,
      'Partiyani tanlang',
      'batches/',
      'product_name',
      filters: {'available': true},
    );
    if (batch == null || !context.mounted) return null;
    var count = '';
    return formDialog<Json>(
      context,
      title: '${batch['product_name']} · ${batch['batch_number']}',
      content: (_, disabled, _) => Column(
        children: [
          Text('Qoldiq: ${batch['remaining_quantity']}'),
          _field('Miqdor', count, disabled, (v) => count = v, numeric: true),
        ],
      ),
      submitLabel: 'Qo‘shish',
      save: () async {
        final amount = _decimal(count, 3, positive: true);
        if (number(amount) > number(batch['remaining_quantity'])) {
          throw const PosError('Miqdor qoldiqdan ko‘p.');
        }
        return {
          'display': '${batch['product_name']} · ${batch['batch_number']}',
          'product': batch['product'],
          'batch': batch['id'],
          'quantity': amount,
        };
      },
    );
  }

  Future<void> _stockDocumentForm(
    BuildContext context, {
    required String title,
    required String endpoint,
    required Json Function() fields,
    required Future<Json?> Function(BuildContext) add,
    required Future<Json?> Function(BuildContext, Json) edit,
    FormContent? header,
    int? documentId,
    List<Json> initialLines = const [],
  }) async {
    final lines = [...initialLines];
    var uncertain = false;
    await formDialog<bool>(
      context,
      title: title,
      content: (update, disabled, submit) => Builder(
        builder: (dialog) => Column(
          children: [
            if (header != null) header(update, disabled, submit),
            for (final line in lines)
              ListTile(
                title: Text('${line['display']}'),
                subtitle: Text('${line['quantity']}'),
                onTap: disabled || uncertain
                    ? null
                    : () async {
                        final edited = await edit(dialog, line);
                        if (dialog.mounted && edited != null) {
                          lines[lines.indexOf(line)] = edited;
                          update();
                        }
                      },
                trailing: IconButton(
                  onPressed: disabled
                      ? null
                      : () {
                          lines.remove(line);
                          update();
                        },
                  tooltip: 'O‘chirish',
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () async {
                      final line = await add(dialog);
                      if (dialog.mounted && line != null) {
                        lines.add(line);
                        update();
                      }
                    },
              icon: const Icon(Icons.add),
              label: const Text('Tovar qo‘shish'),
            ),
          ],
        ),
      ),
      submitLabel: 'Qoralama saqlash',
      save: () async {
        const check = PosError('Saqlash javobi kelmadi. Ro‘yxatni tekshiring.');
        if (uncertain) throw check;
        if (lines.isEmpty) throw const PosError('Kamida bitta tovar qo‘shing.');
        final body = {
          ...fields(),
          'items': [
            for (final line in lines) {...line}..remove('display'),
          ],
        };
        try {
          if (documentId == null) {
            await session.api.post(endpoint, body);
          } else {
            await session.api.request(
              'PATCH',
              '$endpoint$documentId/',
              body: body,
            );
          }
        } catch (error) {
          uncertain =
              documentId == null &&
              (error is! PosError ||
                  error.status == null ||
                  error.status! >= 500);
          if (uncertain) throw check;
          rethrow;
        }
        return true;
      },
    );
  }

  Future<Json?> _writeOffQuantity(BuildContext context, Json line) {
    var amount = '${line['quantity']}';
    return formDialog<Json>(
      context,
      title: '${line['display']}',
      content: (_, busy, _) => _field(
        'Miqdor',
        amount,
        busy,
        (value) => amount = value,
        numeric: true,
      ),
      save: () async => {
        ...line,
        'quantity': _decimal(amount, 3, positive: true),
      },
    );
  }

  Future<void> _writeOffDetail(BuildContext context, Json row) async {
    final path = 'write-offs/${row['id']}/';
    final data = map(await session.api.get(path));
    if (!context.mounted) return;
    final draft = data['status'] == 'draft';
    final description = [
      for (final item in rows(data['items']))
        Text('${item['product_name']} · ${item['quantity']}'),
      Text('Jami: ${money(data['total_amount'])} so‘m'),
    ];
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Hisobdan chiqarish ${data['number']}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: description),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Yopish'),
          ),
          if (draft) ...[
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'edit'),
              child: const Text('Tahrirlash'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'cancel'),
              child: const Text('Qoralamani bekor qilish'),
            ),
            if (session.can('write_off.approve'))
              FilledButton(
                onPressed: () => Navigator.pop(dialog, 'approve'),
                child: const Text('Tasdiqlash'),
              ),
          ],
        ],
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'edit') {
      await _writeOffForm(context, data);
    } else if (await confirm(
      context,
      action == 'approve'
          ? 'Hujjatni tasdiqlaysizmi?'
          : 'Qoralamani bekor qilasizmi?',
      'Tasdiqlash',
    )) {
      await session.api.post('$path$action/', {});
    }
  }

  Future<void> inventory(BuildContext context, Json? row) async {
    if (!session.can('inventory.manage')) {
      throw const PosError('Inventarizatsiya uchun ruxsat yo‘q.');
    }
    Json? document = row;
    if (document == null) {
      var note = '';
      Object? category;
      String categoryName = 'Barcha tovarlar';
      Object? responsible = session.user!['id'];
      String responsibleName =
          '${session.user!['full_name'] ?? session.user!['username'] ?? '#$responsible'}';
      var uncertain = false;
      document = await formDialog<Json>(
        context,
        title: 'Yangi inventarizatsiya',
        content: (update, busy, _) => Builder(
          builder: (dialog) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (session.can('product.view')) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.category_outlined),
                  label: Text('Kategoriya · $categoryName'),
                  onPressed: busy || uncertain
                      ? null
                      : () async {
                          final picked = await _pick(
                            dialog,
                            'Kategoriya',
                            'categories/',
                            'name',
                          );
                          if (picked == null || !dialog.mounted) return;
                          category = picked['id'];
                          categoryName = '${picked['name']}';
                          update();
                        },
                ),
                if (category != null)
                  TextButton(
                    onPressed: busy || uncertain
                        ? null
                        : () {
                            category = null;
                            categoryName = 'Barcha tovarlar';
                            update();
                          },
                    child: const Text('Barcha tovarlarni sanash'),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.person_outline),
                  label: Text('Javobgar · $responsibleName'),
                  onPressed: busy || uncertain
                      ? null
                      : () async {
                          final picked = await _pick(
                            dialog,
                            'Javobgar xodim',
                            'users/cashiers/',
                            'full_name',
                          );
                          if (picked == null || !dialog.mounted) return;
                          responsible = picked['id'];
                          responsibleName = '${picked['full_name']}';
                          update();
                        },
                ),
              ] else
                Text('Javobgar · $responsibleName'),
              const SizedBox(height: 12),
              _field('Izoh', note, busy || uncertain, (value) => note = value),
            ],
          ),
        ),
        save: () async {
          if (uncertain) {
            throw const PosError(
              'Javob kelmadi. Yangi hujjat yuborishdan oldin ro‘yxatni tekshiring.',
            );
          }
          try {
            return await session.api.post('inventories/', {
              'category': category,
              'responsible_user': responsible,
              'note': note.trim(),
            });
          } catch (error) {
            uncertain =
                error is! PosError ||
                error.status == null ||
                error.status! >= 500;
            if (uncertain) {
              throw const PosError(
                'Javob kelmadi. Yangi hujjat yuborishdan oldin ro‘yxatni tekshiring.',
              );
            }
            rethrow;
          }
        },
      );
    }
    if (!context.mounted || document == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _InventoryCount(session, document!)),
    );
  }
}

class _PurchaseDetail extends StatefulWidget {
  const _PurchaseDetail(this.session, this.record);
  final Cashier session;
  final Json record;

  @override
  State<_PurchaseDetail> createState() => _PurchaseDetailState();
}

class _PurchaseDetailState extends State<_PurchaseDetail> {
  late Future<Json> result = load();
  bool busy = false;
  String? error;
  String get path => 'purchases/${widget.record['id']}/';
  bool get canEdit => widget.session.can('purchase.create');

  Future<Json> load() async => map(await widget.session.api.get(path));

  void reload() => setState(() {
    result = load();
  });

  Future<void> edit(Json purchase) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await StoreOperations(widget.session)._editPurchase(context, purchase);
      if (mounted) reload();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply(String operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final receiving = operation == 'receive';
    if (!await confirm(
          context,
          receiving
              ? 'Kirimni qabul qilasizmi?'
              : 'Qoralamani bekor qilasizmi?',
          receiving ? 'Qabul qilish' : 'Bekor qilish',
        ) ||
        !mounted) {
      if (mounted) setState(() => busy = false);
      return;
    }
    try {
      final updated = await widget.session.api.post('$path$operation/', {});
      if (mounted) {
        setState(() {
          result = Future.value(updated);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          result = load();
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Kirim tafsilotlari'),
        automaticallyImplyLeading: !busy,
        actions: [
          IconButton(
            tooltip: 'Yangilash',
            onPressed: busy ? null : reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<Json>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: OutlinedButton(
                  onPressed: reload,
                  child: const Text('Qayta urinish'),
                ),
              );
            }
            final data = snapshot.data!;
            final draft = data['status'] == 'draft';
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '${data['number']}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                info('Holati', statusName(data['status'])),
                info('Ta’minotchi', data['supplier_name']),
                info('Faktura', data['invoice_number']),
                info('Faktura sanasi', data['invoice_date']),
                info('Izoh', data['note']),
                info(
                  'Jami',
                  '${money(data['total_amount'])} so‘m',
                  strong: true,
                ),
                info('To‘langan', '${money(data['paid_amount'])} so‘m'),
                if (data['received_at'] != null)
                  info('Qabul qilingan', timeText(data['received_at'])),
                if (error != null) alert(error!, danger: true),
                const Divider(),
                for (final line in rows(data['items']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${line['product_name']}'),
                    subtitle: Text(
                      [
                        '${quantity(number(line['quantity']))} ${line['package_name'] ?? ''} × ${money(line['cost_price'])} so‘m',
                        if ('${line['batch_number'] ?? ''}'.isNotEmpty)
                          'Partiya ${line['batch_number']}',
                        if (line['expiry_date'] != null)
                          '${line['expiry_date']}',
                      ].join('\n'),
                    ),
                    trailing: Text('${money(line['total'])} so‘m'),
                  ),
                if (draft) ...[
                  const SizedBox(height: 12),
                  if (canEdit)
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => edit(data),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Tahrirlash'),
                    ),
                  if (widget.session.can('purchase.receive'))
                    FilledButton(
                      onPressed: busy ? null : () => apply('receive'),
                      child: const Text('Qabul qilish'),
                    ),
                  if (canEdit)
                    TextButton(
                      onPressed: busy ? null : () => apply('cancel'),
                      child: const Text('Qoralamani bekor qilish'),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _InventoryCount extends StatefulWidget {
  const _InventoryCount(this.session, this.record);
  final Cashier session;
  final Json record;

  @override
  State<_InventoryCount> createState() => _InventoryCountState();
}

class _InventoryCountState extends State<_InventoryCount> {
  late final path = 'inventories/${widget.record['id']}/';
  int page = 1;
  String search = '';
  bool busy = false;
  late Future<List<Object?>> result = load();

  Future<List<Object?>> load() => Future.wait([
    widget.session.api.get(path),
    widget.session.api.get('${path}items/', {
      'page': page,
      'page_size': 30,
      if (search.isNotEmpty) 'search': search,
    }),
  ]);

  void reload() => setState(() {
    result = load();
  });

  Future<void> change(String action) async {
    if (busy) return;
    final prompt = switch (action) {
      'start' => 'Sanashni boshlaysizmi?',
      'cancel' => 'Inventarizatsiyani bekor qilasizmi?',
      _ =>
        'Farqlar omborga yoziladi. Sanalmagan qatorlar hisobga olinmaydi. Yakunlaysizmi?',
    };
    if (!await confirm(context, prompt, 'Tasdiqlash') || !mounted || busy) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.session.api.post('$path$action/', {});
    } catch (error) {
      if (mounted) toast(context, error);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          page = 1;
          result = load();
        });
      }
    }
  }

  Future<void> count(Json row) async {
    if (busy) return;
    var actual = '${row['actual_quantity'] ?? ''}';
    var uncertain = false;
    setState(() => busy = true);
    try {
      await formDialog<bool>(
        context,
        title: '${row['product_name']}',
        content: (_, saving, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            info('Kutilgan miqdor', quantity(number(row['expected_quantity']))),
            const Text(
              'Bo‘sh miqdor saqlansa qator sanalmagan holatga qaytadi.',
            ),
            const SizedBox(height: 12),
            StoreOperations(widget.session)._field(
              'Sanalgan miqdor',
              actual,
              saving || uncertain,
              (value) => actual = value,
              numeric: true,
            ),
          ],
        ),
        save: () async {
          const check = PosError(
            'Javob kelmadi. Qator holatini qayta ochib tekshiring.',
          );
          if (uncertain) throw check;
          final normalized = actual.trim();
          final value = normalized.isEmpty
              ? null
              : StoreOperations(widget.session)._decimal(normalized, 3);
          if (value != null && number(value) > 999999999.999) {
            throw const PosError('Miqdor juda katta.');
          }
          try {
            await widget.session.api.countInventory(
              widget.record['id'] as int,
              row['id'] as int,
              value,
            );
          } catch (error) {
            uncertain =
                error is! PosError ||
                error.status == null ||
                error.status! >= 500;
            if (uncertain) throw check;
            rethrow;
          }
          return true;
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          result = load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.session.can('inventory.manage')) {
      return const Scaffold(body: Center(child: Text('Ruxsat yo‘q.')));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.record['number'] ?? 'Inventarizatsiya'}'),
        actions: [
          IconButton(
            onPressed: busy ? null : reload,
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<Object?>>(
          future: result,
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
                      Text('${snapshot.error}'),
                      OutlinedButton(
                        onPressed: busy ? null : reload,
                        child: const Text('Qayta urinish'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final record = map(snapshot.data![0]);
            final pageData = snapshot.data![1];
            final entries = rows(pageData);
            final next = map(pageData)['next'] != null;
            final status = record['status'];
            final showCost = widget.session.can('stock.view_cost');
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      info('Holati', statusName(status), strong: true),
                      info(
                        'Kategoriya',
                        record['category_name'] ?? 'Barcha tovarlar',
                      ),
                      info('Javobgar', record['responsible_user_name']),
                      info('Qatorlar', record['items_count']),
                      if (record['started_at'] != null)
                        info('Boshlangan', timeText(record['started_at'])),
                      if (record['completed_at'] != null)
                        info('Yakunlangan', timeText(record['completed_at'])),
                      if ('${record['note'] ?? ''}'.isNotEmpty)
                        info('Izoh', record['note']),
                      if (showCost) ...[
                        info(
                          'Kamomad',
                          '${money(record['shortage_amount'])} so‘m',
                        ),
                        info(
                          'Ortiqcha',
                          '${money(record['surplus_amount'])} so‘m',
                        ),
                      ],
                      if (status == 'draft')
                        const Text(
                          'Sanash boshlanganda joriy qoldiq qayd etiladi.',
                        )
                      else ...[
                        const SizedBox(height: 12),
                        TextField(
                          enabled: !busy,
                          decoration: const InputDecoration(
                            labelText: 'Tovar qidirish',
                          ),
                          textInputAction: TextInputAction.search,
                          onSubmitted: (value) => setState(() {
                            search = value.trim();
                            page = 1;
                            result = load();
                          }),
                        ),
                        const SizedBox(height: 8),
                        if (entries.isEmpty)
                          const ListTile(title: Text('Ro‘yxat bo‘sh')),
                        for (final row in entries)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${row['product_name']}'),
                            subtitle: Text(
                              [
                                'Kutilgan: ${quantity(number(row['expected_quantity']))} · Sanaldi: ${row['actual_quantity'] == null ? '—' : quantity(number(row['actual_quantity']))}',
                                if (row['batch'] != null)
                                  'Partiya #${row['batch']} · ${row['batch_expiry'] ?? 'Muddatsiz'}',
                                if (row['difference'] != null)
                                  'Farq: ${quantity(number(row['difference']))}',
                                if (showCost)
                                  'Tannarx: ${money(row['cost_price'])} so‘m',
                                if (showCost &&
                                    row['difference_amount'] != null)
                                  'Farq summasi: ${money(row['difference_amount'])} so‘m',
                              ].join('\n'),
                            ),
                            trailing: status == 'counting'
                                ? const Icon(Icons.edit_outlined)
                                : null,
                            onTap: busy || status != 'counting'
                                ? null
                                : () => count(row),
                          ),
                        if (page > 1 || next)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Oldingi sahifa',
                                icon: const Icon(Icons.chevron_left),
                                onPressed: busy || page == 1
                                    ? null
                                    : () => setState(() {
                                        page--;
                                        result = load();
                                      }),
                              ),
                              Text('$page'),
                              IconButton(
                                tooltip: 'Keyingi sahifa',
                                icon: const Icon(Icons.chevron_right),
                                onPressed: busy || !next
                                    ? null
                                    : () => setState(() {
                                        page++;
                                        result = load();
                                      }),
                              ),
                            ],
                          ),
                      ],
                    ],
                  ),
                ),
                if (status == 'draft' || status == 'counting')
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: busy ? null : () => change('cancel'),
                          child: const Text('Inventarizatsiyani bekor qilish'),
                        ),
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => change(
                                  status == 'draft' ? 'start' : 'complete',
                                ),
                          child: Text(
                            status == 'draft' ? 'Boshlash' : 'Yakunlash',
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
}

extension _ReduceOrNull<T> on Iterable<T> {
  T? reduceOrNull(T Function(T, T) combine) => isEmpty ? null : reduce(combine);
}
