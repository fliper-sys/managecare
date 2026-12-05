import 'package:flutter/material.dart';

/// Plain-language guide to petroleum badges and the pump upload review flow.
class PetroleumBadgeGuideScreen extends StatelessWidget {
  const PetroleumBadgeGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fuel stock and badge guide'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            color: theme.colorScheme.primaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.local_gas_station_outlined, size: 30),
                  SizedBox(height: 10),
                  Text(
                    'A badge is a stock batch, not a pump or a person.',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Each badge tracks fuel received for one product. Its code is a record reference, not a password. The app shortens long codes on screen; the saved code stays unchanged.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Set up fuel stock', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const _GuideStep(
            number: '1',
            icon: Icons.inventory_2_outlined,
            title: 'Check the fuel product',
            description:
                'Make sure Petrol, Diesel, or another fuel is present in this business inventory. Every pump must link to the matching product.',
          ),
          const _GuideStep(
            number: '2',
            icon: Icons.local_shipping_outlined,
            title: 'Record each delivery once',
            description:
                'Enter the received quantity against the correct fuel product using procurement or an evidenced stock adjustment. Keep the supplier, receipt, date, and quantity for reconciliation.',
          ),
          const _GuideStep(
            number: '3',
            icon: Icons.badge_outlined,
            title: 'Understand the badge code',
            description:
                'A badge identifies a received stock batch. Short labels such as “Badge 1” are for easy reading; the unique code remains available as the batch reference. Never use a Petrol batch for Diesel.',
          ),
          const SizedBox(height: 16),
          Text('Submit and review a pump shift',
              style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const _GuideStep(
            number: '4',
            icon: Icons.edit_note_outlined,
            title: 'Submit the shift readings',
            description:
                'Choose the configured pump, confirm its fuel product, enter opening and closing meter readings and payment totals, and attach the required photos. Submission creates a pending review. It does not deduct stock.',
          ),
          const _GuideStep(
            number: '5',
            icon: Icons.fact_check_outlined,
            title: 'Manager checks the evidence',
            description:
                'Compare the readings and photos with the shift record. Correct genuine errors with a note. Approve only when the product, volume, and payment figures are right.',
          ),
          const _GuideStep(
            number: '6',
            icon: Icons.check_circle_outline,
            title: 'Approval records the sale',
            description:
                'A successful approval creates the fuel sale and deducts the approved volume from that product’s badge batches in oldest-first order. The selected badge filter does not choose which batch is consumed.',
          ),
          const SizedBox(height: 16),
          Text('When stock does not change', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const _GuideStep(
            number: '7',
            icon: Icons.warning_amber_outlined,
            title: 'Check the sale and movement',
            description:
                'A review marked approved should have a linked fuel sale and a badge stock movement. Refresh Fuel Stock and the badge list. If no sale or movement exists, do not assume stock was deducted or approve it again; report the upload for reconciliation.',
          ),
          const _GuideStep(
            number: '8',
            icon: Icons.balance_outlined,
            title: 'Resolve product or stock warnings',
            description:
                'A missing inventory product must be restored or the pump and upload relinked to the correct product. A stock shortage needs a verified delivery or physical count recorded through the normal inventory process. Do not create stock to force an approval.',
          ),
          const _GuideStep(
            number: '9',
            icon: Icons.water_drop_outlined,
            title: 'Use a tank dip to reconcile',
            description:
                'Record the actual physical tank quantity, then compare it with expected badge stock. Investigate the variance and correct the ledger only from verified records. A tank dip records a measurement; it is not itself a stock increase.',
          ),
          const SizedBox(height: 12),
          const Divider(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Quick rule: submitted means waiting; approved means a sale and stock movement should exist. The inventory balance is the sum of remaining badge quantities for that fuel product.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({
    required this.number,
    required this.icon,
    required this.title,
    required this.description,
  });

  final String number;
  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              child: Text(number),
            ),
            const SizedBox(width: 12),
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(description, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
