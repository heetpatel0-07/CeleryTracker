import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const green = Color(0xFF247236), amber = Color(0xFFF5B63F), red = Color(0xFFE5633F);
const meals = ['Breakfast', 'Lunch', 'Dinner', 'Snacks'];
// name, category, kcal, protein, carbs, fat (per serving, estimates)
const baseFoods = [
  ['Masala chai with sugar, 1 cup', 'Drinks', 90, 3, 13, 3],
  ['Milk, 1 glass 250 ml', 'Drinks', 150, 8, 12, 8],
  ['Idli, 1 piece', 'Breakfast', 58, 2, 12, 0.4],
  ['Poha, 1 plate', 'Breakfast', 250, 5, 45, 6],
  ['Chapati / roti, 1 medium', 'Roti & rice', 120, 3.5, 18, 3.7],
  ['Plain rice, 1 katori cooked', 'Roti & rice', 205, 4.3, 45, 0.4],
  ['Brown rice, 1 cup cooked', 'Roti & rice', 216, 5, 45, 1.8],
  ['Dal (lentil curry), 1 katori', 'Dal & sabzi', 180, 10, 26, 4],
  ['Rajma, 1 katori', 'Dal & sabzi', 210, 11, 30, 5],
  ['Chole, 1 katori', 'Dal & sabzi', 270, 11, 36, 9],
  ['Paneer, 100 g', 'Dal & sabzi', 265, 18, 3.6, 20],
  ['Samosa, 1', 'Snacks', 260, 4, 30, 14],
];

late SharedPreferences prefs;
Map<String, dynamic> db = {};
final changed = ValueNotifier(0);
void save() { prefs.setString('db', jsonEncode(db)); changed.value++; }
String key(DateTime d) => d.toIso8601String().substring(0, 10);
List day(DateTime d) => (db['log'] ??= {})[key(d)] ?? [];
double total(DateTime d, String f) => day(d).fold(0.0, (s, e) => s + e[f] * e['qty']);
int get target => db['target'] ?? 2000;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  db = jsonDecode(prefs.getString('db') ?? '{}');
  runApp(ValueListenableBuilder(valueListenable: changed, builder: (_, __, ___) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: green, scaffoldBackgroundColor: const Color(0xFFF4F6F1)),
    darkTheme: ThemeData(colorSchemeSeed: green, brightness: Brightness.dark),
    themeMode: db['dark'] == true ? ThemeMode.dark : ThemeMode.light,
    home: db['target'] == null ? const Setup() : const Home(),
  )));
}

Widget box(BuildContext c, Widget child) => Container(
  width: double.infinity, margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(18),
  decoration: BoxDecoration(color: Theme.of(c).colorScheme.surface, borderRadius: BorderRadius.circular(26)),
  child: child);
Widget title(String t) => Padding(padding: const EdgeInsets.only(bottom: 12),
  child: Text(t, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)));

Future<double?> ask(BuildContext c, String label, num start) {
  final t = TextEditingController(text: '$start');
  return showDialog<double>(context: c, builder: (c) => AlertDialog(
    title: Text(label),
    content: TextField(controller: t, autofocus: true, keyboardType: TextInputType.number),
    actions: [TextButton(onPressed: () {
      final v = double.tryParse(t.text);
      if (v != null && v > 0) Navigator.pop(c, v);
    }, child: const Text('Save'))]));
}

class Setup extends StatefulWidget {
  const Setup({super.key});
  @override State<Setup> createState() => _Setup();
}
class _Setup extends State<Setup> {
  int goal = 0;
  bool man = true;
  double age = 25, cm = 170, kg = 65, act = 1.55;
  Widget num_(String l, double v, String u, void Function(double) set) => ListTile(
    title: Text(l), trailing: Text('${v.round()} $u', style: const TextStyle(fontSize: 20)),
    onTap: () async { final n = await ask(context, l, v.round()); if (n != null) setState(() => set(n)); });
  Widget pick<T>(T v, Map<T, String> o, void Function(T) set) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Wrap(spacing: 8, children: [for (final e in o.entries) ChoiceChip(
      label: Text(e.value), selected: v == e.key, onSelected: (_) => setState(() => set(e.key)))]));
  @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
    title("Let's set your daily target"),
    pick(goal, {-250: 'Lose weight', 0: 'Keep my weight', 250: 'Gain weight'}, (v) => goal = v),
    pick(man, {false: 'Woman', true: 'Man'}, (v) => man = v),
    num_('Age', age, 'years', (v) => age = v),
    num_('Height', cm, 'cm', (v) => cm = v),
    num_('Weight', kg, 'kg', (v) => kg = v),
    pick(act, {1.2: 'Mostly sitting', 1.375: 'Light', 1.55: 'Moderate', 1.725: 'Hard', 1.9: 'Athlete'}, (v) => act = v),
    FilledButton(onPressed: () {
      final bmr = 10 * kg + 6.25 * cm - 5 * age + (man ? 5 : -161);
      final t = ((bmr * act + goal) / 10).round() * 10;
      db['target'] = t < (man ? 1500 : 1200) ? (man ? 1500 : 1200) : t;
      db['weights'] = {key(DateTime.now()): kg};
      save();
    }, child: const Text('Continue')),
  ])));
}

void foodSheet(BuildContext context, List f, DateTime date, int meal) {
  double q = 1;
  showModalBottomSheet(context: context, isScrollControlled: true, showDragHandle: true,
    builder: (c) => StatefulBuilder(builder: (c, set) => SafeArea(child: Padding(
      padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(f[0], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        Text('Protein ${(f[3] * q).round()} g · Carbs ${(f[4] * q).round()} g · Fat ${(f[5] * q).round()} g'),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton.filledTonal(onPressed: q > 0.5 ? () => set(() => q -= 0.5) : null, icon: const Icon(Icons.remove)),
          Column(children: [Text('$q ×', style: const TextStyle(fontSize: 32)), Text('${(f[2] * q).round()} kcal')]),
          IconButton.filledTonal(onPressed: () => set(() => q += 0.5), icon: const Icon(Icons.add)),
        ]),
        Wrap(spacing: 8, children: [for (var i = 0; i < 4; i++) ChoiceChip(
          label: Text(meals[i]), selected: meal == i, onSelected: (_) => set(() => meal = i))]),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: () {
          (db['log'] as Map? ?? (db['log'] = {}))[key(date)] = [...day(date),
            {'name': f[0], 'meal': meal, 'qty': q, 'kcal': f[2], 'p': f[3], 'c': f[4], 'f': f[5]}];
          save();
          Navigator.pop(c);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added to ${meals[meal]}')));
        }, child: Text('Add to ${meals[meal]}'))),
      ])))));
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override State<Home> createState() => _Home();
}
class _Home extends State<Home> {
  int tab = 0, meal = 0;
  DateTime date = DateTime.now();
  String query = '', cat = 'All';
  int range = 7;

  int get streak {
    var d = DateTime.now();
    if (day(d).isEmpty) d = DateTime(d.year, d.month, d.day - 1);
    var n = 0;
    while (day(d).isNotEmpty) { n++; d = DateTime(d.year, d.month, d.day - 1); }
    return n;
  }

  Widget today() {
    final eaten = total(date, 'kcal'), left = target - eaten;
    final isToday = key(date) == key(DateTime.now());
    final water = (db['water'] ??= {})[key(date)] ?? 0;
    Widget macro(String n, String f, double goal, Color col) => Expanded(child: Container(
      margin: const EdgeInsets.all(3), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: col.withAlpha(30), border: Border.all(color: col.withAlpha(100)), borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${total(date, f).round()} g', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        Text('$n\nof ${goal.round()} g'),
        LinearProgressIndicator(value: (total(date, f) / goal).clamp(0, 1), color: col),
      ])));
    return ListView(padding: const EdgeInsets.all(16), children: [
      title("Today's plate"),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        IconButton(onPressed: () => setState(() => date = date.subtract(const Duration(days: 1))), icon: const Icon(Icons.chevron_left)),
        Text(isToday ? 'Today' : key(date)),
        IconButton(onPressed: isToday ? null : () => setState(() => date = date.add(const Duration(days: 1))), icon: const Icon(Icons.chevron_right)),
      ]),
      Container(padding: const EdgeInsets.all(24), margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1A7A37), Color(0xFF073F1C)])),
        child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${left.abs().round()}', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800)),
              Text(left < 0 ? 'kcal over' : 'kcal left'),
            ]),
            TweenAnimationBuilder<double>(tween: Tween(end: eaten / target), duration: const Duration(milliseconds: 700),
              builder: (_, v, __) => Stack(alignment: Alignment.center, children: [
                SizedBox(width: 100, height: 100, child: CircularProgressIndicator(value: v.clamp(0, 1), strokeWidth: 12, color: amber, backgroundColor: Colors.white12)),
                Text('${(v * 100).round()}%', style: const TextStyle(fontSize: 22)),
              ])),
          ]),
          const SizedBox(height: 20),
          Text('${eaten.round()} eaten   |   $target daily target'),
        ]))),
      Row(children: [macro('Protein', 'p', target * .25 / 4, green), macro('Carbs', 'c', target * .5 / 4, amber), macro('Fat', 'f', target * .25 / 9, red)]),
      const SizedBox(height: 14),
      box(context, Column(children: [
        for (var m = 0; m < 4; m++) ...[
          ListTile(contentPadding: EdgeInsets.zero, title: Text(meals[m], style: const TextStyle(fontWeight: FontWeight.bold)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Save as thali', icon: const Icon(Icons.bookmark_add_outlined),
                onPressed: day(date).any((e) => e['meal'] == m) ? () {
                  final items = [for (final e in day(date).where((e) => e['meal'] == m)) Map.of(e)];
                  (db['thalis'] ??= []).add({'name': items.map((e) => e['name'].split(',').first).join(' + '), 'items': items});
                  save();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved to My thalis')));
                } : null),
              IconButton.filled(onPressed: () => setState(() { meal = m; tab = 1; }), icon: const Icon(Icons.add)),
            ])),
          for (final e in day(date).where((e) => e['meal'] == m))
            ListTile(dense: true, onTap: () async {
              final n = await ask(context, 'Servings', e['qty']);
              if (n != null) { e['qty'] = n; save(); }
            }, title: Text('${e['name']} × ${e['qty']}'), subtitle: Text('${(e['kcal'] * e['qty']).round()} kcal'),
              trailing: IconButton(icon: const Icon(Icons.close), onPressed: () { day(date).remove(e); save(); })),
        ]
      ])),
      box(context, StreamBuilder(stream: Stream.periodic(const Duration(seconds: 30)), builder: (_, __) {
        final start = DateTime.tryParse(db['fast'] ?? '');
        final t = start == null ? null : DateTime.now().difference(start);
        return ListTile(title: Text(t == null ? 'Fasting timer' : 'Fasting ${t.inHours} h ${t.inMinutes % 60} min'),
          subtitle: Text('Logging streak: $streak days'),
          trailing: FilledButton(onPressed: () { db['fast'] = start == null ? DateTime.now().toIso8601String() : null; save(); },
            child: Text(start == null ? 'Start' : 'End')));
      })),
      box(context, ListTile(title: Text('Water: $water glasses'), trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(onPressed: water > 0 ? () { db['water'][key(date)] = water - 1; save(); } : null, icon: const Icon(Icons.remove)),
        IconButton.filled(onPressed: () { db['water'][key(date)] = water + 1; save(); }, icon: const Icon(Icons.add)),
      ]))),
    ]);
  }

  Widget foods() {
    final all = [...baseFoods, ...(db['mine'] ?? [])];
    final list = all.where((f) => (cat == 'All' || f[1] == cat) && f[0].toLowerCase().contains(query.toLowerCase()));
    return ListView(padding: const EdgeInsets.all(16), children: [
      title('Foods'),
      TextField(onChanged: (v) => setState(() => query = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search all foods')),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final c in ['All', 'Roti & rice', 'Dal & sabzi', 'Breakfast', 'Drinks', 'Snacks', 'My foods'])
          Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text(c), selected: cat == c, onSelected: (_) => setState(() => cat = c)))
      ])),
      TextButton.icon(onPressed: () async {
        final t = TextEditingController();
        final name = await showDialog<String>(context: context, builder: (c) => AlertDialog(title: const Text('Food name'),
          content: TextField(controller: t), actions: [TextButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: const Text('Next'))]));
        if (name == null || name.isEmpty || !mounted) return;
        final v = <double>[];
        for (final l in ['Calories', 'Protein (g)', 'Carbs (g)', 'Fat (g)']) {
          final n = await ask(context, l, 1);
          if (n == null || !mounted) return;
          v.add(n);
        }
        (db['mine'] ??= []).add([name, 'My foods', ...v]);
        save();
      }, icon: const Icon(Icons.add), label: const Text('Add your own food')),
      for (final t in (db['thalis'] ?? [])) box(context, ListTile(
        leading: const Icon(Icons.bookmark), title: Text(t['name']), subtitle: Text('Tap to add to ${meals[meal]}'),
        trailing: IconButton(icon: const Icon(Icons.close), onPressed: () { db['thalis'].remove(t); save(); }),
        onTap: () {
          (db['log'] ??= {})[key(date)] = [...day(date), for (final e in t['items']) {...e, 'meal': meal}];
          save();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added to ${meals[meal]}')));
        })),
      for (final f in list) box(context, ListTile(contentPadding: EdgeInsets.zero, title: Text('${f[0]}'),
        subtitle: Text('Protein ${f[3]} g · Carbs ${f[4]} g · Fat ${f[5]} g'), trailing: Text('${f[2]} kcal'),
        onTap: () => foodSheet(context, f, date, meal))),
    ]);
  }

  Widget progress() {
    final days = [for (var i = range - 1; i >= 0; i--) DateTime.now().subtract(Duration(days: i))];
    final w = Map<String, dynamic>.from(db['weights'] ?? {});
    final dates = w.keys.toList()..sort();
    return ListView(padding: const EdgeInsets.all(16), children: [
      title('Progress'),
      SegmentedButton<int>(segments: const [ButtonSegment(value: 7, label: Text('7 days')), ButtonSegment(value: 30, label: Text('30 days'))],
        selected: {range}, onSelectionChanged: (v) => setState(() => range = v.first)),
      const SizedBox(height: 12),
      box(context, SizedBox(height: 170, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final d in days) Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (range == 7) Text('${total(d, 'kcal').round()}', style: const TextStyle(fontSize: 11)),
          Container(height: (total(d, 'kcal') / target * 110).clamp(2, 130), width: range == 7 ? 24 : 6, color: total(d, 'kcal') > target ? amber : green),
          if (range == 7) Text('${d.day}'),
        ]))
      ]))),
      FilledButton(onPressed: () async {
        final n = await ask(context, 'Weight (kg)', dates.isEmpty ? 65 : w[dates.last]);
        if (n != null) { (db['weights'] ??= {})[key(DateTime.now())] = n; save(); }
      }, child: const Text('Log weight')),
      box(context, Column(children: [
        title('Measurements'),
        for (final part in ['Waist', 'Hips', 'Chest', 'Arm', 'Thigh', 'Neck'])
          ListTile(title: Text(part), trailing: Text('${(db['body']?[part] as Map?)?.values.lastOrNull ?? '-'} cm'), onTap: () async {
            final n = await ask(context, '$part (cm)', (db['body']?[part] as Map?)?.values.lastOrNull ?? 50);
            if (n == null) return;
            ((db['body'] ??= {})[part] ??= {})[key(DateTime.now())] = n;
            save();
          }),
      ])),
      for (final d in dates.reversed) ListTile(title: Text('${w[d]} kg'), trailing: Text(d)),
    ]);
  }

  Widget me() => ListView(padding: const EdgeInsets.all(16), children: [
    title('Me'),
    ListTile(title: const Text('Daily calorie target'), trailing: Text('$target'), onTap: () async {
      final n = await ask(context, 'Daily target (kcal)', target);
      if (n != null) { db['target'] = n.round(); save(); }
    }),
    SwitchListTile(title: const Text('Dark mode'), value: db['dark'] == true, onChanged: (v) { db['dark'] = v; save(); }),
    ListTile(title: const Text('Back up data (copy)'), onTap: () => Clipboard.setData(ClipboardData(text: jsonEncode(db)))),
    ListTile(title: const Text('Restore from clipboard'), onTap: () async {
      try {
        final m = jsonDecode((await Clipboard.getData('text/plain'))!.text!) as Map<String, dynamic>;
        if (m['target'] is! int) throw const FormatException();
        db = m;
        save();
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Clipboard has no valid backup')));
      }
    }),
    ListTile(title: const Text('Delete all data'), onTap: () => showDialog(context: context, builder: (c) => AlertDialog(
      title: const Text('Delete all data?'), actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        TextButton(onPressed: () { Navigator.pop(c); db = {}; save(); }, child: const Text('Delete'))]))),
  ]);

  @override Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: AnimatedSwitcher(duration: const Duration(milliseconds: 200),
      child: KeyedSubtree(key: ValueKey(tab), child: [today, foods, progress, me][tab]()))),
    bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), destinations: const [
      NavigationDestination(icon: Icon(Icons.data_usage), label: 'Today'),
      NavigationDestination(icon: Icon(Icons.restaurant), label: 'Foods'),
      NavigationDestination(icon: Icon(Icons.auto_graph), label: 'Progress'),
      NavigationDestination(icon: Icon(Icons.person_outline), label: 'Me'),
    ]));
}
