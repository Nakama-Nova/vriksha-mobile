import 'package:flutter/material.dart';

import '../api.dart';
import '../kit.dart';
import '../live.dart';
import '../theme.dart';
import '../widgets.dart';
import '../whatsapp.dart';
import 'bill_lines.dart';
import 'razorpay_sheet.dart';
import 'till_screen.dart';
import '../lang.dart';

/// Places that can sell at a counter: those with a till, or a shop (the desktop's rule).
List<Map> sellingPlaces(List<Map> places) =>
    [for (final p in places) if (p['is_active'] != false && (p['has_till'] == true || p['kind'] == 'shop')) p];

/// The last place chosen if it still sells, else the only shop, else the first.
String? startPlace(List<Map> sellers, String? last) {
  if (sellers.isEmpty) return null;
  if (sellers.any((p) => '${p['id']}' == last)) return last;
  final shops = [for (final p in sellers) if (p['kind'] == 'shop') p];
  return '${(shops.length == 1 ? shops : sellers).first['id']}';
}

/// New Bill: find or name the buyer, add products, timber or recovered items, create the bill.
class NewBillScreen extends StatefulWidget {
  const NewBillScreen({super.key});
  @override
  State<NewBillScreen> createState() => _NewBillScreenState();
}

class _NewBillScreenState extends State<NewBillScreen> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _cart = <BillLine>[];
  List<Map<String, dynamic>> _items = [];
  List<Map> _sellers = [];
  static String? _lastPlace; // remembered for as long as the app runs
  TextEditingController? _search;
  String? _loadError;
  bool _busy = false;
  bool _razorpayOn = false;
  // One id per distinct bill: if the answer is lost and the user taps again, the
  // server returns the bill it already recorded instead of billing twice.
  String? _clientId;
  String? _shopState; // the shop's GST state, to show IGST before the bill is saved
  (String, String?) _buyer = ('', null); // phone and GSTIN of the buyer last found
  Listenable? _live; // prices or stock changed on the server; the bill being made is kept

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _live?.removeListener(_loadItems);
    _live = LiveSignal.of(context)?..addListener(_loadItems);
    if (_items.isEmpty && _loadError == null) _loadItems();
  }

  @override
  void dispose() {
    _live?.removeListener(_loadItems);
    _phone.dispose();
    _name.dispose();
    super.dispose();
  }

  /// Asked only when there is a choice: with one place the server fills it in.
  String? get _soldFrom => _sellers.length < 2 ? null : startPlace(_sellers, _lastPlace);

  Future<void> _loadPlaces(ApiClient api) async {
    try {
      final sellers = sellingPlaces(((await api.getJson('/plant-units/')) as List).cast<Map>());
      if (mounted) setState(() => _sellers = sellers);
    } on ApiException {
      // carry on without asking
    }
  }

  Future<void> _loadShopState(ApiClient api) async {
    try {
      final r = await api.getJson('/sales/tax-state') as Map;
      if (mounted) setState(() => _shopState = r['shop_state'] as String?);
    } on ApiException {
      // an older server: show it as before
    }
  }

  Future<void> _loadItems() async {
    final scope = AppScope.of(context);
    _loadPlaces(scope.session.api);
    _loadShopState(scope.session.api);
    scope.session.api.getJson('/online-payments/available').then((v) {
      if (mounted && v is Map) setState(() => _razorpayOn = v['enabled'] == true);
    }).catchError((_) {}); // an older server: no button
    try {
      final items = await scope.session.api.allItems();
      if (mounted) {
        setState(() {
          _items = items;
          _loadError = null;
        });
      }
    } on ApiException catch (e) {
      if (e.status == 401) return; // Session.expire() is already signing out, with its notice
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _add(Map<String, dynamic> item) {
    final id = '${item['id']}';
    final have = _cart.where((l) => l.id == id);
    setState(() {
      _clientId = null;
      if (have.isNotEmpty) {
        have.first.qty++;
      } else {
        _cart.add(BillLine.product(id, '${item['name']}', numOf(item['selling_price']), numOf(item['gst_percent'])));
      }
    });
    _search?.clear();
  }

  num get _subtotal => _cart.fold<num>(0, (a, l) => a + l.base);
  num get _tax => _cart.fold<num>(0, (a, l) => a + l.tax);

  Future<void> _addOwn(Future<BillLine?> Function() ask) async {
    final line = await ask();
    if (line == null || !mounted) return;
    setState(() {
      _clientId = null;
      _cart.add(line);
    });
  }

  Future<void> _lookup() async {
    final phone = _phone.text.trim();
    if (phone.isEmpty) return snack(context, 'Enter a phone number first.'.tr);
    final api = AppScope.of(context).session.api;
    try {
      final c = await api.getJson('/customers/search', {'phone': phone});
      if (!mounted) return;
      if (c is Map) {
        setState(() => _buyer = (phone, c['gstin'] as String?));
        _name.text = '${c['name'] ?? ''}';
        snack(context, 'Buyer found: {0}'.trf([c['name']]));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      snack(context, e.status == 404 ? "No buyer found. Enter the name and we'll save a new record.".tr : e.message);
    }
  }

  Future<void> _razorpay() async {
    if (_cart.isEmpty) return snack(context, 'Please add at least one item.'.tr);
    if (_phone.text.trim().isEmpty || _name.text.trim().isEmpty) return snack(context, "Please enter the buyer's phone number and name.".tr);
    final total = double.parse((_subtotal + _tax).toStringAsFixed(2));
    final paid = await takeByRazorpay(context, total);
    if (paid != null && mounted) await _create(counterId: '${paid['id']}');
  }

  Future<void> _create({String? counterId}) async {
    final phone = _phone.text.trim(), name = _name.text.trim();
    if (phone.isEmpty) return snack(context, "Please enter the buyer's phone number.".tr);
    if (name.isEmpty) return snack(context, "Please enter the buyer's name.".tr);
    if (_cart.isEmpty) return snack(context, 'Please add at least one item.'.tr);
    final api = AppScope.of(context).session.api;
    setState(() => _busy = true);
    Map? sale;
    final ok = await guard(context, () async {
      Object? cust;
      try {
        cust = await api.getJson('/customers/search', {'phone': phone});
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
      }
      cust ??= await api.postJson('/customers', {'name': name, 'phone': phone, 'address': ''});
      _clientId ??= newClientId();
      sale = await api.postJson('/sales', {
        'items': [for (final l in _cart) l.request],
        'location_id': ?_soldFrom,
        'customer_id': (cust as Map)['id'],
        'client_id': _clientId,
        if (counterId != null) ...{'payment_method': 'razorpay', 'payment_status': 'paid', 'counter_payment_id': counterId},
      }) as Map;
    });
    tillChanged.value++; // new takings, or the server just refused for want of a till
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok || sale == null) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Bill created'.tr),
        content: Text('Bill {0}\nTotal {1}'.trf([sale!['invoice_number'], rupees(sale!['total_amount'])])),
        actions: [
          TextButton(
              onPressed: () => sendBillOnWhatsApp(context, api, sale!, name: name, phone: phone),
              child: Text('Send on WhatsApp'.tr)),
          TextButton(onPressed: () => Navigator.pop(d), child: Text('OK'.tr)),
        ],
      ),
    );
    setState(() {
      _cart.clear();
      _clientId = null;
      _phone.clear();
      _name.clear();
    });
    _loadItems(); // stock moved
  }

  @override
  Widget build(BuildContext context) {
    final tax = _tax;
    final away = goesAway(_shopState, _buyer.$1 == _phone.text.trim() ? _buyer.$2 : null);
    return Screen(
      title: 'New bill'.tr,
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  onChanged: (_) => setState(() {}), // the tax shown follows the buyer
                  decoration: InputDecoration(labelText: 'Buyer phone'.tr),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(onPressed: _lookup, child: Text('Search'.tr)),
            ]),
            gap(),
            TextField(controller: _name, decoration: InputDecoration(labelText: 'Buyer name'.tr)),
            gap(14),
            if (_sellers.length >= 2) ...[
              DropdownButtonFormField<String>(
                key: ValueKey('from$_soldFrom'),
                initialValue: _soldFrom,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Sold from'.tr),
                items: [for (final p in _sellers) DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']}'))],
                onChanged: (v) => setState(() {
                  _lastPlace = v;
                  _clientId = null;
                }),
              ),
              gap(),
            ],
            if (tillTarget(_sellers, startPlace(_sellers, _lastPlace),
                    (p) => AppScope.of(context).session.can('pos:till:open', p))
                case final till?)
              TillHint(till),
            if (_loadError != null)
              Text(_loadError!, style: const TextStyle(color: badRed))
            else
              Autocomplete<Map<String, dynamic>>(
                displayStringForOption: (o) => '${o['name']}',
                optionsBuilder: (v) {
                  final q = v.text.trim().toLowerCase();
                  if (q.isEmpty) return const [];
                  return _items.where((i) =>
                      '${i['name']}'.toLowerCase().contains(q) || '${i['sku']}'.toLowerCase().contains(q));
                },
                onSelected: _add,
                fieldViewBuilder: (c, ctl, focus, submit) {
                  _search = ctl;
                  return TextField(
                    controller: ctl,
                    focusNode: focus,
                    decoration: InputDecoration(
                        labelText: 'Search item'.tr, prefixIcon: Icon(Icons.search)),
                  );
                },
              ),
            gap(),
            Wrap(spacing: 10, runSpacing: 8, children: [
              OutlinedButton(onPressed: () => _addOwn(() => addTimber(context, _soldFrom)), child: Text('Add timber'.tr)),
              if (AppScope.of(context).session.can('demolition:building:write'))
                OutlinedButton(
                    onPressed: () => _addOwn(() => addRecovered(context, {for (final l in _cart) l.id})),
                    child: Text('Add recovered'.tr)),
            ]),
            gap(14),
            if (_cart.isEmpty) hint('No items yet. Search above and tap a product to add it.'.tr),
            for (final l in _cart)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RowCard(
                  title: l.name,
                  lines: [
                    if (l.server == null)
                      '{0} each · {1}'.trf([rupees(l.price), rupees(l.base + l.tax)])
                    else ...[
                      l.tag,
                      '${l.unit == null ? '' : '${rupees(l.price)}/${l.unit} · '}${rupees(l.base + l.tax)}',
                    ],
                  ],
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    // timber and recovered lines are removed and added again to change them
                    if (l.server == null) ...[
                      IconButton(
                          onPressed: l.qty > 1 ? () => setState(() { l.qty--; _clientId = null; }) : null,
                          icon: const Icon(Icons.remove_circle_outline)),
                      Text('${l.qty}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      IconButton(
                          onPressed: () => setState(() { l.qty++; _clientId = null; }),
                          icon: const Icon(Icons.add_circle_outline)),
                    ],
                    IconButton(
                        onPressed: () => setState(() { _cart.remove(l); _clientId = null; }),
                        icon: const Icon(Icons.close, color: badRed)),
                  ]),
                ),
              ),
          ]),
        ),
        ActionBar(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (tax > 0) ...[
              kv('Subtotal'.tr, rupees(_subtotal)),
              if (away)
                kv('IGST'.tr, rupees(tax))
              else ...[
                kv('CGST'.tr, rupees(tax / 2)),
                kv('SGST'.tr, rupees(tax / 2)),
              ],
            ],
            SizedBox(
              width: double.infinity,
              // the buttons drop to their own line when the words need the width
              child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('Total {0}'.trf([rupees(_subtotal + tax)]), style: serif(24, color: okGreen)),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TextButton(
                      onPressed: _cart.isEmpty ? null : () => setState(() { _cart.clear(); _clientId = null; }),
                      child: Text('Clear'.tr)),
                  if (_razorpayOn)
                    OutlinedButton(onPressed: _busy ? null : _razorpay, child: Text('Take by Razorpay'.tr)),
                  FilledButton(
                      onPressed: _busy ? null : () => _create(),
                      child: Text(_busy ? 'Creating…'.tr : 'Create bill'.tr)),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
