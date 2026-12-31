import 'dart:convert';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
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
  ['Plain dosa, 1', 'Breakfast', 168, 4, 29, 3.7],
  ['Curd / dahi, 1 katori', 'Drinks', 90, 5, 7, 5],
  ['Black coffee, 1 cup', 'Drinks', 2, 0.3, 0, 0],
  ['Banana, 1 medium', 'Snacks', 105, 1.3, 27, 0.4],
  ['Apple, 1 medium', 'Snacks', 95, 0.5, 25, 0.3],
  ['Egg, boiled, 1', 'Snacks', 78, 6, 0.6, 5],
  ['Chicken curry, 1 katori', 'Dal & sabzi', 240, 20, 6, 15],
  ['Fish curry, 1 katori', 'Dal & sabzi', 200, 18, 5, 12],
  ['Sabzi (mixed veg), 1 katori', 'Dal & sabzi', 150, 4, 15, 8],
  ['Bhindi sabzi, 1 katori', 'Dal & sabzi', 130, 3, 12, 8],
  ['Medu vada, 1 piece', 'Breakfast', 135, 4, 14, 7],
  ['Uttapam, 1', 'Breakfast', 200, 5, 32, 5],
  ['Naan, plain, 1', 'Roti & rice', 290, 8, 53, 4.6],
  ['Tandoori roti, 1', 'Roti & rice', 144, 4.7, 29, 0.7],
];

late SharedPreferences prefs;
final notes = FlutterLocalNotificationsPlugin();
const noteStyle = NotificationDetails(android: AndroidNotificationDetails('reminders', 'Reminders',
  channelDescription: 'Meal, water and weigh-in reminders', importance: Importance.high, priority: Priority.high));
// name: [hour, minute, message]
const reminderDefaults = {
  'Breakfast': [8, 30, 'What did you have for breakfast?'],
  'Lunch': [13, 30, 'Time to log your lunch'],
  'Snacks': [17, 0, 'Had a snack? Log it'],
  'Dinner': [20, 30, 'Time to log your dinner'],
  'Finish your day': [21, 30, 'Check that today is complete'],
  'Weekly weigh-in (Monday)': [8, 0, 'Log your weight for this week'],
  'Water': [9, 0, 'Time for a glass of water'],
};

Future<void> syncReminders() async {
  try {
    await notes.cancelAll();
    final set = db['rem'] as Map? ?? {};
    var id = 0;
    for (final r in reminderDefaults.entries) {
      final cfg = set[r.key];
      final water = r.key == 'Water', weekly = r.key.startsWith('Weekly');
      // water repeats every 2 hours from 9:00 to 21:00
      for (final h in water ? [9, 11, 13, 15, 17, 19, 21] : [cfg?['h'] ?? r.value[0]]) {
        id++;
        if (cfg?['on'] != true) continue;
        final now = DateTime.now();
        var at = DateTime(now.year, now.month, now.day, h as int, (cfg['m'] ?? r.value[1]) as int);
        while (!at.isAfter(now) || weekly && at.weekday != DateTime.monday) {
          at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
        }
        await notes.zonedSchedule(id: id, title: 'Plate', body: r.value[2] as String,
          scheduledDate: tz.TZDateTime.from(at, tz.UTC), notificationDetails: noteStyle,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: weekly ? DateTimeComponents.dayOfWeekAndTime : DateTimeComponents.time);
      }
    }
  } catch (e) {
    debugPrint('Reminders: $e');
  }
}

Future<bool> allowNotes() async => await notes.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
  ?.requestNotificationsPermission() ?? false;

class Reminders extends StatefulWidget {
  const Reminders({super.key});
  @override State<Reminders> createState() => _Reminders();
}
class _Reminders extends State<Reminders> {
  Future<void> put(String name, Map value) async {
    (db['rem'] ??= {})[name] = value;
    save();
    setState(() {});
    await syncReminders();
  }

  void blocked() => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Allow notifications for this app in your phone settings')));

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reminders')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      for (final r in reminderDefaults.entries) Builder(builder: (_) {
        final cfg = Map.of((db['rem']?[r.key] as Map?) ?? {'on': false, 'h': r.value[0], 'm': r.value[1]});
        return SwitchListTile(
          title: Text(r.key),
          subtitle: r.key == 'Water' ? const Text('Every 2 hours, 9:00 to 21:00') : Align(alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () async {
              final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: cfg['h'], minute: cfg['m']));
              if (t != null && mounted) await put(r.key, {...cfg, 'h': t.hour, 'm': t.minute});
            }, child: Text(TimeOfDay(hour: cfg['h'], minute: cfg['m']).format(context)))),
          value: cfg['on'] == true,
          onChanged: (on) async {
            if (on && !await allowNotes()) { if (mounted) blocked(); return; }
            if (mounted) await put(r.key, {...cfg, 'on': on});
          });
      }),
      const SizedBox(height: 16),
      FilledButton(onPressed: () async {
        if (!await allowNotes()) { if (mounted) blocked(); return; }
        await notes.show(id: 99, title: 'Plate', body: 'Reminders are working', notificationDetails: noteStyle);
      }, child: const Text('Send a test notification')),
      const Padding(padding: EdgeInsets.all(12), child: Text('Reminders can arrive a few minutes late, to save battery.')),
    ]));
}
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
  try {
    await notes.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await syncReminders();
  } catch (e) {
    debugPrint('Notifications: $e');
  }
  runApp(ValueListenableBuilder(valueListenable: changed, builder: (_, __, ___) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: green, scaffoldBackgroundColor: const Color(0xFFF4F6F1)),
    darkTheme: ThemeData(colorSchemeSeed: green, brightness: Brightness.dark),
    themeMode: db['dark'] == true ? ThemeMode.dark : ThemeMode.light,
    home: db['target'] == null ? const Setup() : const Home(),
  )));
}

// Motion ideas from React Bits (CountUp, AnimatedContent), written for Flutter
Duration motion(BuildContext c, int ms) => MediaQuery.disableAnimationsOf(c) ? Duration.zero : Duration(milliseconds: ms);
Widget countUp(double v, TextStyle style, [String unit = '']) => Builder(builder: (c) => TweenAnimationBuilder<double>(
  tween: Tween(begin: 0, end: v), duration: motion(c, 900), curve: Curves.easeOutCubic,
  builder: (_, x, __) => Text('${x.round()}$unit', style: style)));
Widget fadeIn(Widget child, [int order = 0]) => Builder(builder: (c) => TweenAnimationBuilder<double>(
  tween: Tween(begin: 0, end: 1), duration: motion(c, 450 + order * 120),
  curve: Interval(order * 120 / (450 + order * 120), 1, curve: Curves.easeOutCubic),
  child: child,
  builder: (_, t, w) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: w))));

Widget box(BuildContext c, Widget child) => fadeIn(Container(
  width: double.infinity, margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(18),
  decoration: BoxDecoration(color: Theme.of(c).colorScheme.surface, borderRadius: BorderRadius.circular(26)),
  child: child));
Widget title(String t) => Padding(padding: const EdgeInsets.only(bottom: 12),
  child: Text(t, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)));

Future<double?> ask(BuildContext c, String label, num start) {
  final t = TextEditingController(text: '$start');
  return showDialog<double>(context: c, builder: (c) => AlertDialog(
    title: Text(label),
    content: TextField(controller: t, autofocus: true, keyboardType: TextInputType.number),
    actions: [TextButton(onPressed: () {
      final v = double.tryParse(t.text);
      if (v != null && (v > 0 || v == 0 && label.endsWith('(g)'))) Navigator.pop(c, v);
    }, child: const Text('Save'))]));
}

class Setup extends StatefulWidget {
  const Setup({super.key});
  @override State<Setup> createState() => _Setup();
}
class _Setup extends State<Setup> {
  int step = 0, goal = 0, rate = 250, age = 25, cm = 170, kg = 65, want = 65;
  bool man = true;
  double act = 1.55, drag = 0;

  int get minKg => (18.5 * cm * cm / 10000).ceil();
  int get plan {
    final bmr = 10 * kg + 6.25 * cm - 5 * age + (man ? 5 : -161);
    final t = ((bmr * act + goal * rate) / 10).round() * 10;
    final low = man ? 1500 : 1200;
    return t < low ? low : t;
  }

  Widget opt(IconData icon, String name, String sub, bool on, VoidCallback tap) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: GestureDetector(onTap: () => setState(tap), child: AnimatedContainer(
      duration: const Duration(milliseconds: 200), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: on ? const Color(0xFFD5F0D7) : Colors.white,
        borderRadius: BorderRadius.circular(24), border: Border.all(color: on ? green : const Color(0xFFE2E8E0), width: 2)),
      child: Row(children: [
        CircleAvatar(radius: 24, backgroundColor: on ? green : const Color(0xFFEDF2EB), child: Icon(icon, color: on ? Colors.white : Colors.black54)),
        const SizedBox(width: 14),
        Expanded(child: Text(sub.isEmpty ? name : '$name\n$sub', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w600))),
        if (on) const Icon(Icons.check_circle, color: green),
      ]))));

  Widget ruler(int v, String unit, int min, int max, void Function(int) put) {
    void move(int d) => setState(() => put((v + d).clamp(min, max)));
    return Column(children: [
      Text('$v $unit', style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w800)),
      Row(children: [
        IconButton.outlined(onPressed: () => move(-1), icon: const Icon(Icons.remove)),
        Expanded(child: GestureDetector(
          onHorizontalDragUpdate: (d) {
            drag -= d.delta.dx;
            final n = drag ~/ 12;
            if (n != 0) { drag -= n * 12; move(n); }
          },
          child: Container(height: 90, color: Colors.transparent, child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = -8; i <= 8; i++) Container(width: i == 0 ? 5 : 2, height: i == 0 ? 80 : (v + i) % 5 == 0 ? 45 : 24, color: i == 0 ? green : Colors.grey),
          ])))),
        IconButton.outlined(onPressed: () => move(1), icon: const Icon(Icons.add)),
      ]),
    ]);
  }

  void go(int d) => setState(() {
    step += d;
    if (step == 5 && goal == 0) step += d;
    if (step == 5) {
      if (goal < 0 && kg <= minKg) { goal = 0; step += d; }
      else { want = goal < 0 ? (kg - 5).clamp(minKg, kg - 1) : kg + 5; }
    }
  });

  void finish() {
    db['target'] = plan;
    db['weights'] = {key(DateTime.now()): kg};
    if (goal != 0) db['goalKg'] = want;
    save();
  }

  @override Widget build(BuildContext context) {
    const names = ['What is your goal?', 'What is your sex?', 'How old are you?', 'How tall are you?', 'What do you weigh now?', 'What weight would you like to reach?', 'How active are you?', 'Your plan'];
    final weeks = ((want - kg).abs() / (rate == 250 ? 0.25 : 0.5)).ceil();
    final body = switch (step) {
      0 => [
        opt(Icons.trending_down, 'Lose weight', 'Eat a little less than you burn', goal == -1, () => goal = -1),
        opt(Icons.arrow_forward, 'Keep my weight', 'Eat about what you burn', goal == 0, () => goal = 0),
        opt(Icons.trending_up, 'Gain weight', 'Eat a little more than you burn', goal == 1, () => goal = 1)],
      1 => [opt(Icons.female, 'Woman', '', !man, () => man = false), opt(Icons.male, 'Man', '', man, () => man = true)],
      2 => [ruler(age, 'years', 18, 90, (v) => age = v), const Text('This plan is for adults.')],
      3 => [ruler(cm, 'cm', 120, 220, (v) => cm = v)],
      4 => [ruler(kg, 'kg', 35, 200, (v) => kg = v)],
      5 => [
        ruler(want, 'kg', goal < 0 ? minKg : kg + 1, goal < 0 ? kg - 1 : 220, (v) => want = v),
        Padding(padding: const EdgeInsets.all(12), child: Text('About $weeks weeks')),
        opt(Icons.spa, 'Gentle', 'about 0.25 kg a week', rate == 250, () => rate = 250),
        opt(Icons.speed, 'Steady', 'about 0.5 kg a week', rate == 500, () => rate = 500)],
      6 => [
        for (final a in [(1.2, Icons.chair, 'Mostly sitting'), (1.375, Icons.directions_walk, 'Light exercise 1–3 days'),
          (1.55, Icons.directions_run, 'Moderate 3–5 days'), (1.725, Icons.fitness_center, 'Hard 6–7 days'), (1.9, Icons.bolt, 'Athlete or physical job')])
          opt(a.$2, a.$3, '', act == a.$1, () => act = a.$1)],
      _ => [
        box(context, Column(children: [
          const Text('Your daily target'),
          Text('$plan kcal', style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, color: green)),
          Text('Protein ${(plan / 16).round()} g · Carbs ${(plan / 8).round()} g · Fat ${(plan / 36).round()} g'),
          if (goal != 0) Text('Reach $want kg in about $weeks weeks (an estimate)'),
        ]))],
    };
    return Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
      Row(children: [
        IconButton(onPressed: step == 0 ? null : () => go(-1), icon: const Icon(Icons.arrow_back)),
        Expanded(child: LinearProgressIndicator(value: (step + 1) / 8, minHeight: 8)),
      ]),
      Expanded(child: ListView(children: [title(names[step]), ...body])),
      SizedBox(width: double.infinity, height: 56, child: FilledButton(
        onPressed: step == 7 ? finish : () => go(1), child: Text(step == 7 ? 'Log my first meal' : 'Continue'))),
    ]))));
  }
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
        if ('${f[0]}'.endsWith(', 100 g')) TextButton(onPressed: () async {
          final g = await ask(c, 'Grams eaten', (q * 100).round());
          if (g != null && c.mounted) set(() => q = g / 100);
        }, child: const Text('Enter grams')),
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
  int range = 7, ftab = 0;
  void refresh() => setState(() {});
  @override void initState() { super.initState(); changed.addListener(refresh); }
  @override void dispose() { changed.removeListener(refresh); super.dispose(); }

  void toast(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m))); }

  Future<void> scan() async {
    var found = false;
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (c) => Scaffold(
      appBar: AppBar(title: const Text('Scan a barcode')),
      body: MobileScanner(onDetect: (r) {
        final v = r.barcodes.firstOrNull?.rawValue;
        if (!found && v != null) { found = true; Navigator.pop(c, v); }
      }))));
    if (code == null) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.https('world.openfoodfacts.org', '/api/v2/product/$code.json'));
      req.headers.set('User-Agent', 'PlateApp/1.0');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final p = jsonDecode(await utf8.decoder.bind(res).join())['product'];
      final n = p?['nutriments'];
      if (n?['energy-kcal_100g'] == null) { toast('No calorie data for this barcode'); return; }
      final food = ['${p['product_name'] ?? code}, 100 g', 'My foods', n['energy-kcal_100g'],
        n['proteins_100g'] ?? 0, n['carbohydrates_100g'] ?? 0, n['fat_100g'] ?? 0];
      (db['mine'] ??= []).removeWhere((f) => f[0] == food[0]);
      db['mine'].add(food);
      save();
      if (mounted) foodSheet(context, food, date, meal);
    } catch (_) {
      toast('Lookup failed. Check your internet connection.');
    } finally {
      client.close();
    }
  }

  Future<void> addPhoto(ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 1200);
      if (x == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(x.path).copy(path);
      (db['photos'] ??= []).add({'path': path, 'date': key(DateTime.now())});
      save();
    } catch (_) {
      toast('Could not add the photo');
    }
  }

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
    Widget macro(String n, String f, double goal, Color col, IconData icon) => Expanded(child: Container(
      margin: const EdgeInsets.all(3), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: col.withAlpha(30), border: Border.all(color: col.withAlpha(100)), borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(radius: 16, backgroundColor: col, child: Icon(icon, size: 18, color: Colors.white)),
        countUp(total(date, f), const TextStyle(fontSize: 22, fontWeight: FontWeight.bold), ' g'),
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
              countUp(left.abs(), const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, color: Colors.white)),
              Text(left < 0 ? 'kcal over' : 'kcal left'),
            ]),
            TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: eaten / target), duration: motion(context, 900),
              builder: (_, v, __) => Stack(alignment: Alignment.center, children: [
                SizedBox(width: 100, height: 100, child: CircularProgressIndicator(value: v.clamp(0, 1), strokeWidth: 12, color: amber, backgroundColor: Colors.white12)),
                Text('${(v * 100).round()}%', style: const TextStyle(fontSize: 22)),
              ])),
          ]),
          const SizedBox(height: 20),
          Text('${eaten.round()} eaten   |   $target daily target'),
        ]))),
      FilledButton.icon(onPressed: scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan a barcode')),
      const SizedBox(height: 10),
      fadeIn(Row(children: [macro('Protein', 'p', target * .25 / 4, green, Icons.egg_alt), macro('Carbs', 'c', target * .5 / 4, amber, Icons.grain), macro('Fat', 'f', target * .25 / 9, red, Icons.water_drop)]), 1),
      const SizedBox(height: 14),
      box(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        title('Add food'),
        SizedBox(width: double.infinity, child: SegmentedButton<int>(showSelectedIcon: false,
          segments: [for (var i = 0; i < 4; i++) ButtonSegment(value: i, label: Text(meals[i], maxLines: 1, style: const TextStyle(fontSize: 11)))],
          selected: {meal}, onSelectionChanged: (v) => setState(() => meal = v.first))),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: () => setState(() => tab = 1), icon: const Icon(Icons.search), label: const Text('Search all foods')),
        Wrap(spacing: 8, children: [
          for (final e in {for (final l in (db['log'] as Map? ?? {}).values) for (final e in l) e['name']: e}.values.toList().reversed.take(3))
            ActionChip(label: Text('${e['name']} · ${e['kcal'].round()}'), onPressed: () {
              (db['log'] ??= {})[key(date)] = [...day(date), {...e, 'meal': meal, 'qty': 1.0}];
              save();
              toast('Added to ${meals[meal]}');
            }),
        ]),
      ])),
      box(context, Column(children: [
        title('Food log'),
        for (var m = 0; m < 4; m++) ...[
          ListTile(contentPadding: EdgeInsets.zero, title: Text(meals[m], style: const TextStyle(fontWeight: FontWeight.bold)),
            leading: CircleAvatar(backgroundColor: amber, child: Icon(const [Icons.wb_twilight, Icons.wb_sunny, Icons.nightlight, Icons.cookie][m], color: Colors.white)),
            subtitle: Text('${day(date).where((e) => e['meal'] == m).fold(0.0, (a, e) => a + e['kcal'] * e['qty']).round()} kcal'),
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
    final veg = db['veg'] == true;
    final all = ftab == 1 ? [...(db['mine'] ?? [])] : [...baseFoods, ...(db['mine'] ?? [])];
    final list = all.where((f) => (ftab == 1 || cat == 'All' || f[1] == cat) &&
      f[0].toLowerCase().contains(query.toLowerCase()) &&
      !(veg && RegExp(r'\b(egg|chicken|fish|mutton|meat|prawn)', caseSensitive: false).hasMatch(f[0])));
    const icons = {'Roti & rice': (Icons.rice_bowl, amber), 'Dal & sabzi': (Icons.soup_kitchen, green),
      'Breakfast': (Icons.breakfast_dining, Color(0xFFD98218)), 'Drinks': (Icons.local_cafe, Color(0xFF2F7FC4)),
      'Snacks': (Icons.cookie, Color(0xFF8E5BC0)), 'My foods': (Icons.restaurant, red)};
    return ListView(padding: const EdgeInsets.all(16), children: [
      title('Foods'),
      SegmentedButton<int>(showSelectedIcon: false, segments: const [
        ButtonSegment(value: 0, label: Text('Foods')), ButtonSegment(value: 1, label: Text('My foods')), ButtonSegment(value: 2, label: Text('My thalis'))],
        selected: {ftab}, onSelectionChanged: (v) => setState(() { ftab = v.first; query = ''; })),
      const SizedBox(height: 10),
      if (ftab == 2) ...[
        if ((db['thalis'] ?? []).isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No thalis yet. On Today, tap the bookmark beside a meal to save one.')),
      for (final t in (db['thalis'] ?? [])) box(context, ListTile(
        leading: const Icon(Icons.bookmark), title: Text(t['name']), subtitle: Text('Tap to add to ${meals[meal]}'),
        trailing: IconButton(icon: const Icon(Icons.close), onPressed: () { db['thalis'].remove(t); save(); }),
        onTap: () {
          (db['log'] ??= {})[key(date)] = [...day(date), for (final e in t['items']) {...e, 'meal': meal}];
          save();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added to ${meals[meal]}')));
        })),
      ] else ...[
        TextFormField(key: ValueKey(ftab), initialValue: query, onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search all foods', filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none))),
        if (ftab == 0) SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (final c in ['All', 'Roti & rice', 'Dal & sabzi', 'Breakfast', 'Drinks', 'Snacks'])
            Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text(c), selected: cat == c, onSelected: (_) => setState(() => cat = c)))
        ])),
        SwitchListTile(title: const Text('Veg only'), subtitle: const Text('Hides egg, meat and fish dishes'), value: veg,
          onChanged: (v) { db['veg'] = v; save(); }),
        if (ftab == 1)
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
        if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No foods found')),
        for (final f in list) box(context, ListTile(contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(backgroundColor: icons[f[1]]?.$2 ?? green, child: Icon(icons[f[1]]?.$1 ?? Icons.restaurant, color: Colors.white)),
          title: Text('${f[0]}'), subtitle: Text('Protein ${f[3]} g · Carbs ${f[4]} g · Fat ${f[5]} g'), trailing: Text('${f[2]} kcal'),
          onTap: () => foodSheet(context, f, date, meal))),
      ],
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
      box(context, Column(children: [
        title('Progress photos'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in (db['photos'] ?? [])) GestureDetector(
            onLongPress: () { final f = File(p['path']); if (f.existsSync()) f.deleteSync(); db['photos'].remove(p); save(); },
            child: Column(children: [
              Image.file(File(p['path']), width: 90, height: 120, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image)),
              Text(p['date'], style: const TextStyle(fontSize: 11)),
            ])),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton(onPressed: () => addPhoto(ImageSource.camera), child: const Text('Camera')),
          TextButton(onPressed: () => addPhoto(ImageSource.gallery), child: const Text('Gallery')),
        ]),
        const Text('Long-press a photo to delete it'),
      ])),
      box(context, Column(children: [
        title('Badges'),
        Wrap(spacing: 8, children: [
          for (final b in {
            'First bite': (db['log'] as Map? ?? {}).values.any((l) => l.isNotEmpty),
            '3-day streak': streak >= 3,
            '7-day streak': streak >= 7,
            'Hydrated': (db['water'] as Map? ?? {}).values.any((v) => v >= 7),
          }.entries) Chip(avatar: Icon(b.value ? Icons.emoji_events : Icons.lock_outline), label: Text(b.key)),
        ]),
      ])),
      for (final d in dates.reversed) ListTile(title: Text('${w[d]} kg'), trailing: Text(d)),
    ]);
  }

  Widget me() => ListView(padding: const EdgeInsets.all(16), children: [
    title('Me'),
    ListTile(leading: const Icon(Icons.notifications_outlined), title: const Text('Reminders'), trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Reminders()))),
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
        await syncReminders();
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Clipboard has no valid backup')));
      }
    }),
    ListTile(title: const Text('Delete all data'), onTap: () => showDialog(context: context, builder: (c) => AlertDialog(
      title: const Text('Delete all data?'), actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        TextButton(onPressed: () { Navigator.pop(c);
          for (final p in (db['photos'] ?? [])) { final f = File(p['path']); if (f.existsSync()) f.deleteSync(); }
          db = {}; save(); syncReminders(); }, child: const Text('Delete'))]))),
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
