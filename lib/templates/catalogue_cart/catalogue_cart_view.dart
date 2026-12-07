import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../business_profiles/business_profile.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/motion.dart';
import '../../design/format.dart';
import 'cart_models.dart';
import 'price_editor.dart';
import 'stock_math.dart';

/// Catalogue and cart screen body shared by the catalogue-and-cart family.
/// Words come from [terms], colour from [accent]; it reads no provider.
class CatalogueCartView extends StatefulWidget {
  const CatalogueCartView({
    super.key,
    required this.items,
    required this.cart,
    required this.terms,
    required this.accent,
    required this.onCheckout,
    this.isLoading = false,
    this.onOutOfStock,
    this.sessions,
  });

  final List<CatalogueItem> items;
  final CartState cart;
  final Terms terms;
  final Color accent;
  final VoidCallback onCheckout;
  final bool isLoading;

  /// Called when the user taps an item with no stock left to add.
  final ValueChanged<CatalogueItem>? onOutOfStock;

  /// When set, a strip of open carts shows above the catalogue. [cart] must be
  /// `sessions.active`; the parent rebuilds when the active cart changes.
  final CartSessions? sessions;

  @override
  State<CatalogueCartView> createState() => _CatalogueCartViewState();
}

class _CatalogueCartViewState extends State<CatalogueCartView> {
  String _query = '';
  String? _category;
  CatalogueLayout _layout = CatalogueLayout.list;
  static const _layoutKey = 'catalogue_layout';

  @override
  void initState() {
    super.initState();
    _loadLayout();
  }

  Future<void> _loadLayout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = layoutFromName(prefs.getString(_layoutKey));
      if (mounted && saved != _layout) setState(() => _layout = saved);
    } catch (_) {
      // No saved choice (or no storage in a test): stay on the list.
    }
  }

  Future<void> _setLayout(CatalogueLayout next) async {
    if (next == _layout) return;
    setState(() => _layout = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_layoutKey, next.name);
    } catch (_) {}
  }

  List<String> get _categories {
    final set = <String>{for (final i in widget.items) if (i.category.isNotEmpty) i.category};
    return set.toList()..sort();
  }

  List<CatalogueItem> get _visible {
    final q = _query.trim().toLowerCase();
    return [
      for (final i in widget.items)
        if ((_category == null || i.category == _category) && (q.isEmpty || i.name.toLowerCase().contains(q))) i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final visible = _visible;
    final cats = _categories;

    return Stack(children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.sessions != null) _SessionStrip(sessions: widget.sessions!, accent: widget.accent),
        if (widget.items.any((i) => i.hasWholesale))
          _ModeToggle(cart: widget.cart, accent: widget.accent),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
          child: Row(children: [
            Expanded(
              child: ManageField(
                accent: widget.accent,
                hint: 'Search ${widget.terms.items.toLowerCase()}',
                prefixIcon: Icons.search_rounded,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(width: AppTokens.s8),
            _LayoutToggle(layout: _layout, accent: widget.accent, onChanged: _setLayout),
          ]),
        ),
        if (cats.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, 0),
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(AppTokens.rCard),
                border: Border.all(color: t.line),
              ),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: AppTokens.s8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.tune_rounded, size: 17, color: widget.accent),
                      const SizedBox(width: 6),
                      Text('CATEGORY', style: AppType.sans(size: 10, weight: FontWeight.w800, color: t.inkMuted, letterSpacing: 0.5)),
                      const SizedBox(width: AppTokens.s8),
                      Container(width: 1, height: 22, color: t.line),
                      const SizedBox(width: AppTokens.s8),
                    ]),
                  ),
                  ManageChip(label: 'All', on: _category == null, accent: widget.accent, onTap: () => setState(() => _category = null)),
                  for (final c in cats)
                    ManageChip(label: c, on: _category == c, accent: widget.accent, onTap: () => setState(() => _category = c)),
                ],
              ),
            ),
          ),
        Expanded(child: _body(context, visible)),
      ]),
      Positioned(
        left: AppTokens.s16,
        right: AppTokens.s16,
        bottom: AppTokens.s16,
        child: ListenableBuilder(
          listenable: widget.cart,
          builder: (context, _) => AnimatedSwitcher(
            duration: Motion.scaled(context, Motion.sheet),
            reverseDuration: Motion.scaled(context, Motion.press),
            switchInCurve: Motion.bounce,
            switchOutCurve: Motion.snappy,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, 0.8), end: Offset.zero).animate(anim),
                child: child,
              ),
            ),
            child: widget.cart.isEmpty
                ? const SizedBox.shrink(key: ValueKey('cart-bar-empty'))
                : _CartBar(key: const ValueKey('cart-bar'), cart: widget.cart, accent: widget.accent, terms: widget.terms, onTap: widget.onCheckout),
          ),
        ),
      ),
    ]);
  }

  Widget _body(BuildContext context, List<CatalogueItem> visible) {
    if (widget.isLoading) {
      return ListView.separated(
        padding: const EdgeInsets.all(AppTokens.s16),
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
        itemBuilder: (_, __) => const SkeletonBlock(height: 68, radius: AppTokens.rRow),
      );
    }
    if (widget.items.isEmpty) {
      return _Empty(title: 'No ${widget.terms.items.toLowerCase()} yet', body: 'Add your first ${widget.terms.item.toLowerCase()} to start selling.');
    }
    if (visible.isEmpty) {
      return _Empty(title: 'Nothing matches', body: 'Try another search or category.');
    }
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (context, _) {
        Widget stepper(CatalogueItem item, int qty, bool soldOut) => _Stepper(
              item: item,
              qty: qty,
              soldOut: soldOut,
              accent: widget.accent,
              onAdd: () {
                if (!widget.cart.add(item)) widget.onOutOfStock?.call(item);
              },
              onMinus: () => widget.cart.decrement(item.id),
            );
        double left(CatalogueItem item) => remainingStock(item.stock, widget.cart.lineOf(item.id)?.inventoryQty ?? 0);
        void editPrice(CatalogueItem item) {
          final l = widget.cart.lineOf(item.id);
          if (l != null) showPriceEditor(context, widget.cart, l);
        }

        if (_layout == CatalogueLayout.grid) {
          final cols = gridColumns(MediaQuery.sizeOf(context).width);
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 112),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: AppTokens.s8, crossAxisSpacing: AppTokens.s8, mainAxisExtent: 176),
            itemCount: visible.length,
            itemBuilder: (context, i) {
              final item = visible[i];
              final qty = widget.cart.qtyOf(item.id);
              return _ItemTile(
                item: item,
                qty: qty,
                remaining: left(item),
                price: widget.cart.lineOf(item.id)?.unitPrice ?? widget.cart.listPriceOf(item),
                custom: widget.cart.lineOf(item.id)?.overridden ?? false,
                canEdit: widget.cart.canEditPrice,
                onEditPrice: () => editPrice(item),
                accent: widget.accent,
                stepper: stepper(item, qty, item.stock <= 0),
              );
            },
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 112),
          itemCount: visible.length,
          separatorBuilder: (_, __) => const SizedBox(height: AppTokens.s8),
          itemBuilder: (context, i) {
            final item = visible[i];
            final qty = widget.cart.qtyOf(item.id);
            return _ItemRow(
              price: widget.cart.lineOf(item.id)?.unitPrice ?? widget.cart.listPriceOf(item),
              custom: widget.cart.lineOf(item.id)?.overridden ?? false,
              canEdit: widget.cart.canEditPrice,
              onEditPrice: () => editPrice(item),
              item: item,
              qty: qty,
              remaining: left(item),
              accent: widget.accent,
              stepper: stepper(item, qty, item.stock <= 0),
            );
          },
        );
      },
    );
  }
}

class _ProductEmoji extends StatelessWidget {
  const _ProductEmoji({required this.emoji, required this.accent, required this.size});
  final String emoji;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final value = emoji.trim().isEmpty ? '📦' : emoji.trim();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTokens.tint(accent, amount: 0.10),
        borderRadius: BorderRadius.circular(AppTokens.rControl),
      ),
      child: Text(value, maxLines: 1, style: TextStyle(fontSize: size * 0.52, height: 1)),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.price, required this.custom, required this.canEdit, required this.onEditPrice, required this.item, required this.qty, required this.remaining, required this.accent, required this.stepper});
  final double price;
  final bool custom;
  final bool canEdit;
  final VoidCallback onEditPrice;
  final CatalogueItem item;
  final int qty;
  final double remaining;
  final Color accent;
  final Widget stepper;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12, vertical: AppTokens.s8),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.rRow),
        border: Border.all(color: qty > 0 ? accent : t.line),
      ),
      child: Row(children: [
        _ProductEmoji(emoji: item.emoji, accent: accent, size: 38),
        const SizedBox(width: AppTokens.s12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
            const SizedBox(height: 2),
            Row(children: [
              if (qty > 0 && canEdit)
                TactilePressable(
                  onTap: onEditPrice,
                  semanticLabel: 'Edit price of ${item.name}',
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(formatNairaPrecise(price), style: AppType.mono(size: 13, weight: FontWeight.w700, color: custom ? t.warning : t.ink)),
                      const SizedBox(width: 4),
                      Icon(Icons.edit_outlined, size: 14, color: custom ? t.warning : t.inkMuted),
                    ]),
                  ),
                )
              else
                Text(formatNairaPrecise(price), style: AppType.mono(size: 13, color: custom ? t.warning : t.inkMuted)),
              const SizedBox(width: AppTokens.s8),
              _StockBadge(remaining: remaining, unit: item.unit, soldOut: item.stock <= 0),
            ]),
          ]),
        ),
        stepper,
      ]),
    );
  }
}

/// Add button that turns into a minus / count / plus stepper once the item is
/// in the cart. Shared by the list row and the grid tile.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.item, required this.qty, required this.soldOut, required this.accent, required this.onAdd, required this.onMinus});
  final CatalogueItem item;
  final int qty;
  final bool soldOut;
  final Color accent;
  final VoidCallback onAdd;
  final VoidCallback onMinus;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return AnimatedSwitcher(
      duration: Motion.scaled(context, Motion.press),
      switchInCurve: Motion.bounce,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: FadeTransition(opacity: anim, child: child)),
      child: qty == 0
          ? _RoundBtn(key: const ValueKey('add'), icon: Icons.add_rounded, label: 'Add ${item.name}', onTap: soldOut ? null : onAdd, accent: accent, filled: true)
          : Row(key: const ValueKey('stepper'), mainAxisSize: MainAxisSize.min, children: [
              _RoundBtn(icon: Icons.remove_rounded, label: 'Remove one ${item.name}', onTap: onMinus, accent: accent, filled: false),
              SizedBox(
                width: 32,
                // The count pops each time it changes, as the demo's stepper does.
                child: TweenAnimationBuilder<double>(
                  key: ValueKey<int>(qty),
                  tween: Tween<double>(begin: 1.35, end: 1),
                  duration: Motion.scaled(context, Motion.press),
                  curve: Motion.bounce,
                  builder: (context, v, child) => Transform.scale(scale: v, child: child),
                  child: Text('$qty', textAlign: TextAlign.center, style: AppType.mono(size: 16, weight: FontWeight.w700, color: t.ink)),
                ),
              ),
              _RoundBtn(icon: Icons.add_rounded, label: 'Add one more ${item.name}', onTap: onAdd, accent: accent, filled: true),
            ]),
    );
  }
}

class _StockBadge extends StatelessWidget {
  const _StockBadge({required this.remaining, required this.unit, required this.soldOut});
  final double remaining;
  final String unit;
  final bool soldOut;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final level = stockLevel(remaining);
    final label = stockLabel(remaining, unit: unit, onHand: !soldOut);
    final color = switch (level) {
      StockLevel.ok => t.inkMuted,
      StockLevel.low => t.warning,
      StockLevel.none => t.danger,
    };
    return AnimatedSwitcher(
      duration: Motion.scaled(context, Motion.press),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(anim), child: child),
      ),
      child: Row(
        key: ValueKey(label),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(level == StockLevel.none ? Icons.remove_shopping_cart_outlined : Icons.inventory_2_outlined, size: 13, color: color),
          const SizedBox(width: 4),
          Text(label, style: AppType.sans(size: 12, weight: level == StockLevel.ok ? FontWeight.w500 : FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}

/// One item as a grid tile: name, price, live stock and the add stepper.
class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.qty, required this.remaining, required this.price, required this.custom, required this.canEdit, required this.onEditPrice, required this.accent, required this.stepper});
  final CatalogueItem item;
  final int qty;
  final double remaining;
  final double price;
  final bool custom;
  final bool canEdit;
  final VoidCallback onEditPrice;
  final Color accent;
  final Widget stepper;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final priceText = Text(formatNairaPrecise(price), style: AppType.mono(size: 14, weight: FontWeight.w700, color: custom ? t.warning : t.ink));
    return Container(
      padding: const EdgeInsets.all(AppTokens.s12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppTokens.rRow),
        border: Border.all(color: qty > 0 ? accent : t.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _ProductEmoji(emoji: item.emoji, accent: accent, size: 36),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink, height: 1.2)),
          )),
        ]),
        const SizedBox(height: AppTokens.s4),
        if (qty > 0 && canEdit)
          TactilePressable(
            onTap: onEditPrice,
            semanticLabel: 'Edit price of ${item.name}',
            child: Row(mainAxisSize: MainAxisSize.min, children: [priceText, const SizedBox(width: 4), Icon(Icons.edit_outlined, size: 13, color: custom ? t.warning : t.inkMuted)]),
          )
        else
          priceText,
        const SizedBox(height: AppTokens.s4),
        _StockBadge(remaining: remaining, unit: item.unit, soldOut: item.stock <= 0),
        const Spacer(),
        Align(alignment: Alignment.centerRight, child: stepper),
      ]),
    );
  }
}

/// List / grid switch beside the search field.
class _LayoutToggle extends StatelessWidget {
  const _LayoutToggle({required this.layout, required this.accent, required this.onChanged});
  final CatalogueLayout layout;
  final Color accent;
  final ValueChanged<CatalogueLayout> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget seg(CatalogueLayout l, IconData icon, String label) {
      final on = layout == l;
      return TactilePressable(
        onTap: () => onChanged(l),
        semanticLabel: label,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? AppTokens.tint(accent, amount: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTokens.rControl),
          ),
          child: Icon(icon, size: 20, color: on ? accent : t.inkMuted),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg(CatalogueLayout.list, Icons.view_agenda_outlined, 'List view'),
        seg(CatalogueLayout.grid, Icons.grid_view_rounded, 'Grid view'),
      ]),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({super.key, required this.icon, required this.label, required this.onTap, required this.accent, required this.filled});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color accent;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: filled ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTokens.rControl),
            border: Border.all(color: filled ? accent : t.line),
          ),
          child: Icon(icon, size: 22, color: filled ? t.onAccent : t.ink),
        ),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({super.key, required this.cart, required this.accent, required this.terms, required this.onTap});
  final CartState cart;
  final Color accent;
  final Terms terms;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: 'Review ${cart.count} items, ${formatNairaPrecise(cart.total)}',
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rCard), boxShadow: t.cardShadow),
        child: Row(children: [
          Text('${cart.count} ${cart.count == 1 ? terms.item.toLowerCase() : terms.items.toLowerCase()}',
              style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.onAccent)),
          const Spacer(),
          OdometerText(value: cart.total, startFrom: cart.total, duration: const Duration(milliseconds: 380), format: formatNairaPrecise, style: AppType.mono(size: 17, weight: FontWeight.w700, color: t.onAccent)),
          const SizedBox(width: AppTokens.s8),
          Icon(Icons.arrow_forward_rounded, size: 20, color: t.onAccent),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.s24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: AppType.sans(size: 16, weight: FontWeight.w700, color: t.ink)),
          const SizedBox(height: AppTokens.s8),
          Text(body, textAlign: TextAlign.center, style: AppType.sans(size: 13, color: t.inkMuted)),
        ]),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.cart, required this.accent});
  final CartState cart;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, 0),
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(AppTokens.rCard),
            border: Border.all(color: t.line),
          ),
          child: Row(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.sell_outlined, size: 17, color: accent),
                const SizedBox(width: 6),
                Text('PRICE', style: AppType.sans(size: 10, weight: FontWeight.w800, color: t.inkMuted, letterSpacing: 0.5)),
              ]),
            ),
            Expanded(child: _ModeSegment(label: 'Retail', selected: cart.mode == PriceMode.retail, accent: accent, onTap: () => cart.setMode(PriceMode.retail))),
            Expanded(child: _ModeSegment(label: 'Wholesale', selected: cart.mode == PriceMode.wholesale, accent: accent, onTap: () => cart.setMode(PriceMode.wholesale))),
          ]),
        ),
      ),
    );
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({required this.label, required this.selected, required this.accent, required this.onTap});
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: '$label pricing',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 38),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppTokens.tint(accent, amount: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTokens.rControl),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, weight: FontWeight.w700, color: selected ? t.ink : t.inkMuted)),
      ),
    );
  }
}

class _SessionStrip extends StatelessWidget {
  const _SessionStrip({required this.sessions, required this.accent});
  final CartSessions sessions;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ListenableBuilder(
      listenable: sessions,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, 0),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(AppTokens.rCard),
            border: Border.all(color: t.line),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.s8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.shopping_bag_outlined, size: 17, color: accent),
                  const SizedBox(width: 6),
                  Text('CARTS', style: AppType.sans(size: 10, weight: FontWeight.w800, color: t.inkMuted, letterSpacing: 0.5)),
                  const SizedBox(width: AppTokens.s8),
                  Container(width: 1, height: 22, color: t.line),
                  const SizedBox(width: AppTokens.s8),
                ]),
              ),
              for (var i = 0; i < sessions.length; i++)
                ManageChip(
                  label: sessions.countAt(i) == 0 ? sessions.labelAt(i) : '${sessions.labelAt(i)} · ${sessions.countAt(i)}',
                  on: i == sessions.activeIndex,
                  accent: accent,
                  onTap: () => sessions.switchTo(i),
                ),
              if (sessions.length > 1)
                Padding(
                  padding: const EdgeInsets.only(right: AppTokens.s8),
                  child: TactilePressable(
                    onTap: () => sessions.close(sessions.activeIndex),
                    semanticLabel: 'Close ${sessions.labelAt(sessions.activeIndex)}',
                    child: SizedBox(width: 40, height: 44, child: Icon(Icons.close_rounded, size: 20, color: t.inkMuted)),
                  ),
                ),
              TactilePressable(
                onTap: sessions.create,
                semanticLabel: 'New cart',
                child: SizedBox(width: 40, height: 44, child: Icon(Icons.add_rounded, size: 22, color: accent)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
