import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../providers/business_provider.dart';
import '../../../../providers/retail_provider.dart';

/// Read-only view of fuel stock batches, ordered oldest first to match FIFO use.
class PetroleumBatchListScreen extends StatefulWidget {
  const PetroleumBatchListScreen({super.key, this.initialBatches});

  /// Optional static rows for widget tests and previews.
  final List<Map<String, dynamic>>? initialBatches;

  @override
  State<PetroleumBatchListScreen> createState() =>
      _PetroleumBatchListScreenState();
}

class _PetroleumBatchListScreenState extends State<PetroleumBatchListScreen> {
  String? _productId;
  String? _error;
  bool _loading = true;

  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(
            value?.toString().replaceAll(',', '').trim() ?? '') ??
        0;
  }

  DateTime? _date(dynamic value) {
    if (value is DateTime) return value;
    return DateTime.tryParse(value?.toString() ?? '');
  }

  String _quantity(dynamic value, String unit) =>
      '${_number(value).toStringAsFixed(3)}${unit.isEmpty ? '' : ' $unit'}';

  String _sourceLabel(dynamic value) {
    switch (value?.toString().toLowerCase()) {
      case 'opening':
        return 'Opening stock';
      case 'procurement':
        return 'Delivery / procurement';
      case 'adjustment':
        return 'Stock adjustment';
      default:
        return value?.toString() ?? 'Unknown source';
    }
  }

  Future<void> _load() async {
    if (widget.initialBatches != null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final businessId =
          context.read<BusinessProvider>().currentBusiness?.id.trim() ?? '';
      if (businessId.isEmpty) throw StateError('No business is selected');
      final retail = context.read<RetailProvider>();
      await retail.initialize(businessId);
      await retail.loadPetroleumBadges(forceRefresh: true);
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialBatches != null) {
      _loading = false;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final badges = widget.initialBatches ??
        context.watch<RetailProvider>().petroleumBadges;
    final products = <String, String>{};
    for (final badge in badges) {
      final id = (badge['product_id'] ?? badge['productId'] ?? '').toString();
      if (id.isEmpty) continue;
      products[id] =
          (badge['product_name'] ?? badge['productName'] ?? badge['name'] ?? id)
              .toString();
    }
    final productFilter = products.containsKey(_productId) ? _productId : null;
    final rows = badges.where((badge) {
      final id = (badge['product_id'] ?? badge['productId'] ?? '').toString();
      return productFilter == null || id == productFilter;
    }).toList(growable: false);
    String unitFor(Map<String, dynamic> row) =>
        (row['unit'] ?? row['product_unit'] ?? row['productUnit'] ?? '')
            .toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fuel stock batches'),
        actions: [
          IconButton(
            tooltip: 'Refresh batches',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: DropdownButtonFormField<String?>(
                        value: productFilter,
                        decoration: const InputDecoration(
                          labelText: 'Fuel product',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All products'),
                          ),
                          ...products.entries.map(
                            (entry) => DropdownMenuItem<String?>(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _productId = value),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Card(
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.info_outline),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Batches are listed oldest first. Approved pump sales consume eligible batches in FIFO order; this screen is for viewing and identifying batches, not choosing the batch for a sale.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: rows.isEmpty
                          ? const Center(
                              child: Text(
                                  'No fuel batches found for this product.'),
                            )
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: ListView.builder(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 24),
                                itemCount: rows.length,
                                itemBuilder: (context, index) {
                                  final row = rows[index];
                                  final productId = (row['product_id'] ??
                                          row['productId'] ??
                                          '')
                                      .toString();
                                  final productName = (row['product_name'] ??
                                          row['productName'] ??
                                          products[productId] ??
                                          'Fuel product')
                                      .toString();
                                  final unit = unitFor(row);
                                  final batchCode = (row['badge_code'] ??
                                          row['badgeCode'] ??
                                          'Batch ${index + 1}')
                                      .toString();
                                  final createdAt = _date(
                                    row['created_at'] ?? row['createdAt'],
                                  );
                                  final createdLabel = createdAt == null
                                      ? 'Creation time unavailable'
                                      : 'Created ${DateFormat.yMMMd().add_jm().format(createdAt.toLocal())}';
                                  final remaining = _number(
                                    row['remaining_quantity'] ??
                                        row['remainingQuantity'],
                                  );
                                  final received = _number(
                                    row['received_quantity'] ??
                                        row['receivedQuantity'],
                                  );
                                  final allocated = _number(
                                    row['allocated_quantity'] ??
                                        row['allocatedQuantity'],
                                  );
                                  final lastMoved = _date(
                                    row['last_movement_at'] ??
                                        row['lastMovementAt'],
                                  );
                                  final supplier = (row['supplier_name'] ??
                                          row['supplierName'] ??
                                          '')
                                      .toString();
                                  final reference =
                                      (row['reference'] ?? '').toString();
                                  final lastMovementType =
                                      row['last_movement_type']?.toString();
                                  final lastMovementNote =
                                      row['last_movement_note']?.toString();
                                  final procurementId =
                                      row['procurement_id']?.toString();
                                  final inventoryBatchId =
                                      row['inventory_batch_id']?.toString();
                                  final badgeId = (row['id'] ?? '').toString();

                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    child: ExpansionTile(
                                      leading: CircleAvatar(
                                        child: Text('${index + 1}'),
                                      ),
                                      title: Text(
                                        batchCode,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        '$productName · ${_quantity(remaining, unit)} remaining',
                                      ),
                                      childrenPadding:
                                          const EdgeInsets.fromLTRB(
                                              16, 0, 16, 16),
                                      children: [
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: SelectableText(
                                            'Full batch code: $batchCode',
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        _BatchInfoRow(
                                          label: 'Product',
                                          value: productName,
                                        ),
                                        _BatchInfoRow(
                                          label: 'Received',
                                          value: _quantity(received, unit),
                                        ),
                                        _BatchInfoRow(
                                          label: 'Remaining',
                                          value: _quantity(remaining, unit),
                                          emphasize: true,
                                        ),
                                        _BatchInfoRow(
                                          label: 'Allocated to sales',
                                          value: _quantity(allocated, unit),
                                        ),
                                        _BatchInfoRow(
                                          label: 'Source',
                                          value: _sourceLabel(
                                              row['source_type'] ??
                                                  row['sourceType']),
                                        ),
                                        _BatchInfoRow(
                                          label: 'Created',
                                          value: createdLabel,
                                        ),
                                        if (supplier.isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Supplier',
                                            value: supplier,
                                          ),
                                        if (reference.isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Reference',
                                            value: reference,
                                          ),
                                        if (procurementId != null &&
                                            procurementId.isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Procurement record',
                                            value: procurementId,
                                          ),
                                        if (inventoryBatchId != null &&
                                            inventoryBatchId.isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Inventory batch',
                                            value: inventoryBatchId,
                                          ),
                                        if (row['created_by_name'] != null &&
                                            row['created_by_name']
                                                .toString()
                                                .isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Recorded by',
                                            value: row['created_by_name']
                                                .toString(),
                                          ),
                                        if (lastMovementType != null)
                                          _BatchInfoRow(
                                            label: 'Last movement',
                                            value: [
                                              lastMovementType,
                                              if (row['last_movement_quantity'] !=
                                                  null)
                                                _quantity(
                                                    row['last_movement_quantity'],
                                                    unit),
                                              if (lastMoved != null)
                                                DateFormat.yMMMd()
                                                    .add_jm()
                                                    .format(
                                                        lastMoved.toLocal()),
                                            ].join(' · '),
                                          ),
                                        if (lastMovementNote != null &&
                                            lastMovementNote.isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Movement note',
                                            value: lastMovementNote,
                                          ),
                                        if (badgeId.isNotEmpty)
                                          _BatchInfoRow(
                                            label: 'Batch record ID',
                                            value: badgeId,
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                    ),
                  ],
                ),
    );
  }
}

class _BatchInfoRow extends StatelessWidget {
  const _BatchInfoRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 132,
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
                    ),
              ),
            ),
            Expanded(
              child: SelectableText(
                value,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight:
                          emphasize ? FontWeight.w700 : FontWeight.normal,
                    ),
              ),
            ),
          ],
        ),
      );
}
