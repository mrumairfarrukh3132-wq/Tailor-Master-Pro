import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDb.instance.init();
  final prefs = await AppDb.instance.rows('settings');
  final settings = {for (final r in prefs) r['key'].toString(): r['value']?.toString() ?? ''};
  appCurrency = settings['currency'] ?? 'PKR';
  appLanguage = settings['language'] ?? 'English';
  appThemeMode.value = settings['theme'] == 'Dark' ? ThemeMode.dark : ThemeMode.light;
  runApp(const TailorApp());
}
const navy = Color(0xFF14213D);
const violet = Color(0xFF7657C8);
const gold = Color(0xFFD6AE58);
final fmt = NumberFormat('#,##0.00');
String appCurrency = 'PKR';
String appLanguage = 'English';
final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.light);
String money(num value) => appCurrency + ' ' + fmt.format(value);

class AppDb {
  AppDb._();
  static final instance = AppDb._();
  late Database db;
  Future<void> init() async {
    final root = await getDatabasesPath();
    db = await openDatabase(p.join(root, 'tailor_master_pro.db'), version: 4,
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT,customer_code TEXT,name TEXT,phone TEXT,address TEXT,gender TEXT,notes TEXT,reference TEXT)');
        await d.execute('CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT,number TEXT,customer_id INTEGER,item TEXT,category TEXT,qty INTEGER,total REAL,advance REAL,balance REAL,status TEXT,delivery TEXT,notes TEXT)');
        await d.execute('CREATE TABLE stock(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,category TEXT,qty REAL,unit TEXT,min_qty REAL,buy REAL)');
        await d.execute('CREATE TABLE measurements(id INTEGER PRIMARY KEY AUTOINCREMENT,customer_id INTEGER,garment TEXT,unit TEXT,data TEXT,created TEXT)');
        await d.execute('CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT,amount REAL,method TEXT,kind TEXT,created TEXT,customer_id INTEGER,order_id INTEGER,payer_name TEXT,source TEXT,details TEXT)');
        await d.execute('CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT,title TEXT,category TEXT,amount REAL,created TEXT)');
        await d.execute('CREATE TABLE designs(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,category TEXT,details TEXT)');
        await d.execute('CREATE TABLE workers(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,role TEXT,rate REAL)');
        await d.execute('CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT)');
        await d.insert('settings', {'key':'shop','value':'Tailor Master Pro'});
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await d.execute('ALTER TABLE customers ADD COLUMN customer_code TEXT');
          await d.execute('ALTER TABLE orders ADD COLUMN customer_id INTEGER');
        }
        if (oldVersion < 3) {
          final cs = await d.query('customers', columns: ['id','customer_code']);
          for (final row in cs) {
            final id = row['id'] as int;
            final code = (row['customer_code'] ?? '').toString();
            if (code.isEmpty || code.contains(r'${')) {
              await d.update('customers', {'customer_code':'CUS-' + id.toString().padLeft(5,'0')}, where:'id=?', whereArgs:[id]);
            }
          }
        }
        if (oldVersion < 4) {
          await d.execute('ALTER TABLE customers ADD COLUMN reference TEXT');
          await d.execute('ALTER TABLE payments ADD COLUMN customer_id INTEGER');
          await d.execute('ALTER TABLE payments ADD COLUMN order_id INTEGER');
          await d.execute('ALTER TABLE payments ADD COLUMN payer_name TEXT');
          await d.execute('ALTER TABLE payments ADD COLUMN source TEXT');
          await d.execute('ALTER TABLE payments ADD COLUMN details TEXT');
        }
      });
  }
  Future<List<Map<String,Object?>>> rows(String table) =>
      db.query(table, orderBy: table == 'settings' ? null : 'id DESC');
  Future<int> add(String table, Map<String,Object?> values) => db.insert(table, values);
  Future<double> sum(String table) async {
    final r = await db.rawQuery('SELECT COALESCE(SUM(amount),0) AS n FROM ' + table);
    return (r.first['n'] as num).toDouble();
  }
}
String dateText(Object? value) {
  if (value == null) return '—';
  final d = DateTime.tryParse(value.toString());
  return d == null ? value.toString() : DateFormat('dd MMM yyyy').format(d);
}
Future<void> notifyUser(BuildContext c, String text) async {
  await ScaffoldMessenger.of(c).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, backgroundColor: const Color(0xFF18794E), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), content: Row(children: [const Icon(Icons.check_circle, color: Colors.white), const SizedBox(width: 10), Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)))]), duration: const Duration(seconds: 2))).closed;
}
Widget empty(String text) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(text)));
Widget stat(String title, String value, IconData icon, Color color, {VoidCallback? onTap}) => InkWell(onTap:onTap, borderRadius:BorderRadius.circular(16), child: Container(
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(color: color.withOpacity(.09), borderRadius: BorderRadius.circular(16)),
  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: color), const SizedBox(height: 8),
    Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
    Text(title, style: const TextStyle(fontSize: 12)),
  ]),
));

Future<Map<String,String>> readSettings() async { final rows=await AppDb.instance.rows('settings'); return {for(final r in rows) r['key'].toString():r['value']?.toString()??''}; }
Future<Map<String,Object?>?> customerForOrder(Map<String,Object?> order) async { final id=order['customer_id']; if(id==null)return null; final rows=await AppDb.instance.db.query('customers',where:'id=?',whereArgs:[id]); return rows.isEmpty?null:rows.first; }
Future<void> shareOrderReceipt(Map<String,Object?> order) async { final customer=await customerForOrder(order); final settings=await readSettings(); final file=await createReceiptImage(order,customer,settings); await Share.shareXFiles([XFile(file.path)],text:'Receipt '+order['number'].toString()); }
Future<File> createReceiptImage(Map<String,Object?> order, Map<String,Object?>? customer, Map<String,String> settings) async {
  const width = 576.0;
  const pad = 28.0;
  final shop = (settings['shop']?.trim().isNotEmpty == true) ? settings['shop']!.trim() : 'TAILOR MASTER PRO';
  final lines = <String>[
    shop.toUpperCase(),
    if ((settings['address'] ?? '').trim().isNotEmpty) settings['address']!.trim(),
    if ((settings['phone'] ?? '').trim().isNotEmpty) 'Phone: ' + settings['phone']!.trim(),
    '================================================',
    '                 RECEIPT / ORDER SLIP',
    '------------------------------------------------',
    'ORDER ID: ${order['number']}',
    'DATE: ' + DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now()),
    'CUSTOMER ID: ${customer?['customer_code'] ?? 'WALK-IN'}',
    'CUSTOMER: ${customer?['name'] ?? 'Walk-in customer'}',
    'PHONE: ${customer?['phone'] ?? '—'}',
    '------------------------------------------------',
    'ITEM: ${order['item']}',
    'CATEGORY: ${order['category']}',
    'QUANTITY: ${order['qty']}',
    'DELIVERY: ' + dateText(order['delivery']),
    'STATUS: ${order['status']}',
    '------------------------------------------------',
    'TOTAL:       ' + money(order['total'] as num),
    'ADVANCE:     ' + money(order['advance'] as num),
    'BALANCE DUE: ' + money(order['balance'] as num),
    if ((order['notes'] ?? '').toString().trim().isNotEmpty) 'NOTES: ${order['notes']}',
    '------------------------------------------------',
    '          THANK YOU FOR YOUR BUSINESS!',
    '              Please visit again.',
  ];
  final painters = <TextPainter>[];
  var height = 24.0;
  for (var i = 0; i < lines.length; i++) {
    final style = (i == 0 || i == 4 || i >= lines.length - 2)
        ? const TextStyle(fontSize: 25, color: Colors.black, fontWeight: FontWeight.bold, fontFamily: 'monospace')
        : const TextStyle(fontSize: 22, color: Colors.black, fontFamily: 'monospace');
    final painter = TextPainter(text: TextSpan(text: lines[i], style: style), textDirection: ui.TextDirection.ltr)
      ..layout(maxWidth: width - pad * 2);
    painters.add(painter);
    height += painter.height + 12;
  }
  height += 28;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(Colors.white, BlendMode.src);
  var y = 22.0;
  for (final painter in painters) {
    painter.paint(canvas, Offset(pad, y));
    y += painter.height + 12;
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width.toInt(), height.ceil());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final dir = await getApplicationDocumentsDirectory();
  final safe = (order['number'] ?? 'receipt').toString().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final file = File(p.join(dir.path, 'Receipt_' + safe + '.png'));
  await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
  return file;
}


Future<File> createPaymentReceiptImage(Map<String,Object?> payment,Map<String,String> settings) async {
 const width=576.0,pad=28.0;
 final lines=<String>[
 (settings['shop']?.trim().isNotEmpty==true?settings['shop']!.trim():'TAILOR MASTER PRO').toUpperCase(),
 if((settings['address']??'').trim().isNotEmpty)settings['address']!.trim(),
 if((settings['phone']??'').trim().isNotEmpty)'Phone: '+settings['phone']!.trim(),
 '================================================','                 PAYMENT RECEIPT','------------------------------------------------',
 'RECEIPT NO: PAY-${payment['id']}','DATE: '+dateText(payment['created']),
 'RECEIVED FROM: ${payment['payer_name']??'—'}','SOURCE: ${payment['source']??'—'}',
 'CUSTOMER ID: ${payment['customer_id']??'Non-customer'}','ORDER ID: ${payment['order_id']??'—'}',
 'PURPOSE: ${payment['kind']??'—'}','METHOD: ${payment['method']??'—'}','------------------------------------------------',
 'AMOUNT RECEIVED: '+money(payment['amount'] as num),
 if((payment['details']??'').toString().trim().isNotEmpty)'DETAILS: ${payment['details']}',
 '------------------------------------------------','          THANK YOU FOR YOUR PAYMENT!'
 ];
 final painters=<TextPainter>[];var height=24.0;
 for(var i=0;i<lines.length;i++){final st=(i==0||i==4||i==lines.length-1)?const TextStyle(fontSize:25,color:Colors.black,fontWeight:FontWeight.bold,fontFamily:'monospace'):const TextStyle(fontSize:22,color:Colors.black,fontFamily:'monospace');final tp=TextPainter(text:TextSpan(text:lines[i],style:st),textDirection:ui.TextDirection.ltr)..layout(maxWidth:width-pad*2);painters.add(tp);height+=tp.height+12;}
 final rec=ui.PictureRecorder();final canvas=Canvas(rec);canvas.drawColor(Colors.white,BlendMode.src);var y=18.0;
 final lp=settings['logo_path']??'';
 if(lp.isNotEmpty&&File(lp).existsSync()){try{final codec=await ui.instantiateImageCodec(await File(lp).readAsBytes(),targetWidth:150);final frame=await codec.getNextFrame();final im=frame.image;canvas.drawImageRect(im,Rect.fromLTWH(0,0,im.width.toDouble(),im.height.toDouble()),Rect.fromLTWH((width-150)/2,y,150,90),Paint()..filterQuality=FilterQuality.high);y+=100;im.dispose();codec.dispose();}catch(_){}}
 for(final tp in painters){tp.paint(canvas,Offset(pad,y));y+=tp.height+12;}
 final pic=rec.endRecording();final img=await pic.toImage(width.toInt(),(height+y).ceil());final bytes=await img.toByteData(format:ui.ImageByteFormat.png);img.dispose();
 final dir=await getApplicationDocumentsDirectory();final file=File(p.join(dir.path,'Payment_Receipt_${payment['id']}.png'));await file.writeAsBytes(bytes!.buffer.asUint8List(),flush:true);return file;
}

class TailorApp extends StatelessWidget {
  const TailorApp({super.key});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<ThemeMode>(
    valueListenable: appThemeMode,
    builder: (context, mode, _) => MaterialApp(
      title: 'Tailor Master Pro', debugShowCheckedModeBanner: false, themeMode: mode,
      theme: ThemeData(useMaterial3: true, brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: violet, primary: navy, secondary: gold),
        scaffoldBackgroundColor: const Color(0xFFF5F6FA),
        appBarTheme: const AppBarTheme(backgroundColor: navy, foregroundColor: Colors.white),
        cardTheme: CardThemeData(color: Colors.white, elevation: 1, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      ),
      darkTheme: ThemeData(useMaterial3:true, brightness:Brightness.dark, colorScheme:ColorScheme.fromSeed(seedColor:violet,brightness:Brightness.dark)),
      home: Directionality(textDirection:(appLanguage=='Urdu'||appLanguage=='Arabic')?ui.TextDirection.rtl:ui.TextDirection.ltr,child:const MainTabs()),
    ),
  );
}

class MainTabs extends StatefulWidget {
  const MainTabs({super.key});
  @override State<MainTabs> createState() => _MainTabsState();
}
class _MainTabsState extends State<MainTabs> {
  int index = 0;
  final pages = const [Dashboard(), OrdersPage(), CustomersPage(), StockPage(), MorePage()];
  @override
  Widget build(BuildContext c) => Scaffold(
    body: SafeArea(child: pages[index]),
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (v) => setState(() => index = v),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.dashboard), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Orders'),
        NavigationDestination(icon: Icon(Icons.people), label: 'Customers'),
        NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
        NavigationDestination(icon: Icon(Icons.grid_view), label: 'More'),
      ],
    ),
  );
}


class ClockPanel extends StatefulWidget { const ClockPanel({super.key}); @override State<ClockPanel> createState()=>_ClockPanelState(); }
class _ClockPanelState extends State<ClockPanel>{
 String theme='Classic';
 final themes=<String,Color>{'Classic':navy,'Ocean':const Color(0xFF075985),'Royal':const Color(0xFF5B21B6),'Emerald':const Color(0xFF065F46),'Sunset':const Color(0xFF9A3412)};
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{final x=await AppDb.instance.db.query('settings',where:'key=?',whereArgs:['clock_theme']);if(x.isNotEmpty&&mounted)setState(()=>theme=(x.first['value']??'Classic').toString());}
 Future<void> _choose(String v)async{setState(()=>theme=v);await AppDb.instance.db.insert('settings',{'key':'clock_theme','value':v},conflictAlgorithm:ConflictAlgorithm.replace);}
 @override Widget build(BuildContext c)=>StreamBuilder<DateTime>(stream:Stream<DateTime>.periodic(const Duration(seconds:1),(_)=>DateTime.now()),initialData:DateTime.now(),builder:(c,s){
 final now=s.data??DateTime.now();final col=themes[theme]??navy;
 return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:LinearGradient(colors:[col,col.withOpacity(.78)]),borderRadius:BorderRadius.circular(22),boxShadow:[BoxShadow(color:col.withOpacity(.2),blurRadius:12,offset:const Offset(0,5))]),child:Column(children:[
 Row(children:[const Icon(Icons.schedule,color:Colors.white70),const SizedBox(width:7),const Expanded(child:Text('LIVE CLOCK',style:TextStyle(color:Colors.white,fontWeight:FontWeight.bold,letterSpacing:1))),DropdownButtonHideUnderline(child:DropdownButton<String>(value:theme,dropdownColor:col,iconEnabledColor:Colors.white,style:const TextStyle(color:Colors.white),items:themes.keys.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v){if(v!=null)_choose(v);} ))]),
 const SizedBox(height:12),Row(children:[
 Expanded(child:Column(children:[const Text('DIGITAL',style:TextStyle(color:Colors.white70,fontSize:10)),const SizedBox(height:5),Text(DateFormat('hh:mm:ss').format(now),style:const TextStyle(color:Colors.white,fontSize:25,fontWeight:FontWeight.bold,fontFeatures:[ui.FontFeature.tabularFigures()])),Text(DateFormat('EEEE, dd MMM yyyy').format(now),style:const TextStyle(color:Colors.white70,fontSize:10))])),
 Container(width:1,height:82,color:Colors.white24),const SizedBox(width:12),
 Expanded(child:Column(children:[const Text('ANALOG',style:TextStyle(color:Colors.white70,fontSize:10)),const SizedBox(height:4),SizedBox(width:84,height:84,child:CustomPaint(painter:AnalogClockPainter(now,col)))]))
 ])]));});
 }
}
class AnalogClockPainter extends CustomPainter{
 final DateTime time;final Color color;AnalogClockPainter(this.time,this.color);
 @override void paint(Canvas canvas,Size size){
 final c=Offset(size.width/2,size.height/2),r=size.width*.46;
 canvas.drawCircle(c,r,Paint()..color=Colors.white);
 canvas.drawCircle(c,r,Paint()..color=Colors.white70..style=PaintingStyle.stroke..strokeWidth=2);
 for(int i=0;i<60;i++){final a=i*math.pi/30;final major=i%5==0;final p1=Offset(c.dx+(r-(major?9:5))*math.cos(a),c.dy+(r-(major?9:5))*math.sin(a));final p2=Offset(c.dx+(r-2)*math.cos(a),c.dy+(r-2)*math.sin(a));canvas.drawLine(p1,p2,Paint()..color=major?color:color.withOpacity(.35)..strokeWidth=major?2:1..strokeCap=StrokeCap.round);}
 final sec=time.second/60,min=(time.minute+sec)/60,hour=((time.hour%12)+min)/12;
 void hand(double f,double len,double w,Color col){final a=f*2*math.pi-math.pi/2;canvas.drawLine(c,Offset(c.dx+len*math.cos(a),c.dy+len*math.sin(a)),Paint()..color=col..strokeWidth=w..strokeCap=StrokeCap.round);}
 hand(hour,r*.48,4,color);hand(min,r*.68,2.8,color);hand(sec,r*.78,1.2,Colors.red);canvas.drawCircle(c,3,Paint()..color=Colors.red);
 }
 @override bool shouldRepaint(covariant AnalogClockPainter old)=>old.time.second!=time.second||old.color!=color;
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override State<Dashboard> createState() => _DashboardState();
}
class _DashboardState extends State<Dashboard> {
  int orders = 0, pending = 0, customers = 0, lowStock = 0;
  double paid = 0, expenses = 0, balance = 0;
  String shopLogo = '';
  bool loading = true;
  Future<void> load() async {
    final db = AppDb.instance;
    final os = await db.rows('orders');
    final cs = await db.rows('customers');
    final ss = await db.rows('stock');
    final p = await db.sum('payments');
    final e = await db.sum('expenses');
    final settingRows = await db.rows('settings');
    final settings = {for (final row in settingRows) row['key'].toString(): row['value']?.toString() ?? ''};
    if (!mounted) return;
    setState(() {
      orders = os.length;
      pending = os.where((r) => !['Delivered','Cancelled'].contains(r['status'])).length;
      customers = cs.length;
      lowStock = ss.where((r) => (r['qty'] as num) <= (r['min_qty'] as num)).length;
      paid = p; expenses = e;
      shopLogo = settings['logo_path'] ?? '';
      balance = os.fold<double>(0, (a,r) => a + (r['balance'] as num).toDouble());
      loading = false;
    });
  }
  @override void initState() { super.initState(); load(); }
  @override
  Widget build(BuildContext c) => RefreshIndicator(
    onRefresh: load,
    child: ListView(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
        child: Row(children: [
          Container(width: 58, height: 58, decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(14)),
            clipBehavior: Clip.antiAlias,
            child: shopLogo.isNotEmpty && File(shopLogo).existsSync()
              ? Image.file(File(shopLogo), fit: BoxFit.contain)
              : const Center(child: Text('MT', style: TextStyle(color: gold, fontSize: 23, fontWeight: FontWeight.bold, fontFamily: 'serif')))),
          const SizedBox(width: 12),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('TAILOR MASTER PRO', style: TextStyle(color: navy, fontWeight: FontWeight.bold, letterSpacing: 1)),
            Text('Your tailoring workspace', style: TextStyle(color: Colors.black54, fontSize: 12)),
          ])),
          FilledButton.icon(
            onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const OrderForm())),
            icon: const Icon(Icons.add, size: 18), label: const Text('New order')),
        ]),
      ),
      const SizedBox(height:12),
      Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:ClockPanel()),
      if (loading) const LinearProgressIndicator()
      else Padding(
        padding: const EdgeInsets.all(14),
        child: GridView.count(
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2, childAspectRatio: 1.6, crossAxisSpacing: 9, mainAxisSpacing: 9,
          children: [
            stat('Orders', orders.toString(), Icons.receipt, violet, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrdersPage()))),
            stat('Pending', pending.toString(), Icons.pending_actions, Colors.orange, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrdersPage(pendingOnly:true)))),
            stat('Customers', customers.toString(), Icons.people, violet, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const CustomersPage()))),
            stat('Low stock', lowStock.toString(), Icons.warning, Colors.red, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const StockPage()))),
            stat('Payments', money(paid), Icons.payments, Colors.green, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AccountsPage()))),
            stat('Outstanding', money(balance), Icons.account_balance_wallet, Colors.deepOrange, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrdersPage()))),
            stat('Expenses', money(expenses), Icons.money_off, Colors.blueGrey, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AccountsPage()))),
            stat('Cash movement', money(paid-expenses), Icons.analytics, navy, onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AccountsPage()))),
          ],
        ),
      ),
    ]),
  );
}

class OrdersPage extends StatefulWidget {
  final bool pendingOnly;
  const OrdersPage({super.key,this.pendingOnly=false});
  @override State<OrdersPage> createState() => _OrdersPageState();
}
class _OrdersPageState extends State<OrdersPage> {
  List<Map<String,Object?>> data = [];
  final statuses = ['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready','Delivered','Cancelled'];
  Future<void> load() async { data = await AppDb.instance.rows('orders'); if (mounted) setState(() {}); }
  @override void initState() { super.initState(); load(); }
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text(widget.pendingOnly ? 'Pending orders' : 'All orders')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const OrderForm())).then((_) => load()),
      icon: const Icon(Icons.add), label: const Text('New order')),
    body: (widget.pendingOnly ? data.where((r)=>!['Delivered','Cancelled'].contains(r['status'])).toList() : data).isEmpty ? empty('No orders saved yet.') : ListView(
      children: (widget.pendingOnly ? data.where((r)=>!['Delivered','Cancelled'].contains(r['status'])).toList() : data).map((r) => Card(child: ListTile(
        title: Text(r['number'].toString() + ' · ' + r['item'].toString()),
        subtitle: Text(r['status'].toString() + ' · Due ' + dateText(r['delivery']) +
          '\nBalance ' + money(r['balance'] as num)),
        onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>OrderDetails(order:r))),
        trailing: Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Share receipt again',icon:const Icon(Icons.share),onPressed:()=>shareOrderReceipt(r)),PopupMenuButton<String>(
          onSelected: (v) async {
            await AppDb.instance.db.update('orders', {'status':v}, where:'id=?', whereArgs:[r['id']]);
            load();
          },
          itemBuilder: (_) => statuses.map((v) => PopupMenuItem(value:v, child:Text(v))).toList(),
        )]),
      ))).toList(),
    ),
  );
}

class OrderDetails extends StatelessWidget {
  final Map<String,Object?> order;
  const OrderDetails({super.key,required this.order});
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Order details'),actions:[IconButton(icon:const Icon(Icons.share),onPressed:()=>shareOrderReceipt(order))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    Text(order['number'].toString(),style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),
    ListTile(title:const Text('Item'),subtitle:Text(order['item'].toString())),
    ListTile(title:const Text('Category'),subtitle:Text(order['category'].toString())),
    ListTile(title:const Text('Quantity'),subtitle:Text(order['qty'].toString())),
    ListTile(title:const Text('Status'),subtitle:Text(order['status'].toString())),
    ListTile(title:const Text('Delivery date'),subtitle:Text(dateText(order['delivery']))),
    ListTile(title:const Text('Total'),subtitle:Text(money(order['total'] as num))),
    ListTile(title:const Text('Advance'),subtitle:Text(money(order['advance'] as num))),
    ListTile(title:const Text('Balance'),subtitle:Text(money(order['balance'] as num))),
    if ((order['notes']??'').toString().isNotEmpty) ListTile(title:const Text('Notes'),subtitle:Text(order['notes'].toString())),
  ]));
}

class OrderForm extends StatefulWidget {
  const OrderForm({super.key});
  @override State<OrderForm> createState() => _OrderFormState();
}
class _OrderFormState extends State<OrderForm> {
  final item = TextEditingController();
  final qty = TextEditingController(text:'1');
  final charge = TextEditingController();
  final advance = TextEditingController(text:'0');
  final notes = TextEditingController();
  String category = 'Men';
  String status = 'New';
  int? customerId;
  List<Map<String,Object?>> customers = [];
  @override void initState() { super.initState(); _loadCustomers(); }
  Future<void> _loadCustomers() async { customers = await AppDb.instance.rows('customers'); if (mounted) setState(() {}); }
  DateTime due = DateTime.now().add(const Duration(days:7));
  double get total => (double.tryParse(charge.text) ?? 0) * (int.tryParse(qty.text) ?? 1);
  Widget field(String label, TextEditingController c) => Padding(
    padding: const EdgeInsets.only(top:9),
    child: TextField(controller:c, decoration:InputDecoration(labelText:label)),
  );
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('New order')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      if (customers.isNotEmpty) DropdownButtonFormField<int>(value:customerId, decoration:const InputDecoration(labelText:'Select customer (Customer ID)'), items:customers.map((r)=>DropdownMenuItem<int>(value:r['id'] as int,child:Text("${r['customer_code'] ?? 'CUS-${r['id']}'} · ${r['name']}"))).toList(), onChanged:(v)=>setState(()=>customerId=v)),
      if (customers.isEmpty) const Padding(padding:EdgeInsets.only(bottom:8),child:Text('No customers saved yet. Add a customer first to link this order.')),
      field('Garment / item',item),
      DropdownButtonFormField<String>(
        initialValue: category,
        items: ['Men','Women','Children','Bridal','Alteration','Uniform','Other']
          .map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
        onChanged:(v)=>setState(()=>category=v!),
      ),
      field('Quantity',qty), field('Stitching charge per item',charge), field('Advance received',advance),
      DropdownButtonFormField<String>(
        initialValue: status,
        items: ['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready']
          .map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
        onChanged:(v)=>setState(()=>status=v!),
      ),
      ListTile(
        title: const Text('Delivery date'),
        subtitle: Text(DateFormat('dd MMM yyyy').format(due)),
        trailing: const Icon(Icons.calendar_month),
        onTap: () async {
          final selected = await showDatePicker(context:c,initialDate:due,
            firstDate:DateTime.now().subtract(const Duration(days:365)),
            lastDate:DateTime.now().add(const Duration(days:3650)));
          if (selected != null) setState(()=>due=selected);
        },
      ),
      field('Special instructions',notes),
      Text('Total ' + money(total) + ' | Balance ' + money(total-(double.tryParse(advance.text)??0))),
      const SizedBox(height:12),
      FilledButton(onPressed:save,child:const Text('Save order')),
    ]),
  );
  Future<void> save() async {
    final q = int.tryParse(qty.text) ?? 0;
    final a = double.tryParse(advance.text) ?? 0;
    final amount = total;
    if (item.text.trim().isEmpty || q < 1 || amount < 0 || a < 0 || a > amount) {
      await notifyUser(context,'Check item, quantity, total and advance.');
      return;
    }
    final count = Sqflite.firstIntValue(await AppDb.instance.db.rawQuery('SELECT COUNT(*) FROM orders')) ?? 0;
    await AppDb.instance.add('orders', {
      'number':'TMP-' + DateTime.now().year.toString() + '-' + (count+1).toString().padLeft(5,'0'),
      'customer_id':customerId,'item':item.text,'category':category,'qty':q,'total':amount,'advance':a,
      'balance':amount-a,'status':status,'delivery':DateFormat('yyyy-MM-dd').format(due),'notes':notes.text,
    });
    if (a > 0) {
      await AppDb.instance.add('payments', {'amount':a,'method':'Cash','kind':'Order advance','created':DateTime.now().toIso8601String()});
    }
    if (mounted) {
      final orderId = Sqflite.firstIntValue(await AppDb.instance.db.rawQuery('SELECT MAX(id) FROM orders')) ?? count+1;
      final order = (await AppDb.instance.db.query('orders', where:'id=?', whereArgs:[orderId])).first;
      Map<String,Object?>? customer;
      if (customerId != null) {
        final found = await AppDb.instance.db.query('customers', where:'id=?', whereArgs:[customerId]);
        if (found.isNotEmpty) customer = found.first;
      }
      final settingsRows = await AppDb.instance.rows('settings');
      final settings = {for (final row in settingsRows) row['key'].toString():row['value']?.toString() ?? ''};
      final receiptFile = await createReceiptImage(order, customer, settings);
      await showDialog<void>(context:context, builder:(dc)=>AlertDialog(
        title:const Row(children:[Icon(Icons.check_circle,color:Color(0xFF18794E)),SizedBox(width:8),Expanded(child:Text('Order saved successfully'))]),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          Text('Order ' + order['number'].toString() + ' · Thermal receipt preview'),
          const SizedBox(height:12),
          ConstrainedBox(constraints:const BoxConstraints(maxHeight:360),child:InteractiveViewer(child:Image.file(receiptFile,fit:BoxFit.contain))),
        ]),
        actions:[
          TextButton.icon(onPressed:() async { if (dc.mounted) Navigator.pop(dc); if (mounted) await notifyUser(context,'Receipt image saved successfully.'); },icon:const Icon(Icons.save_alt),label:const Text('Saved')),
          FilledButton.icon(onPressed:() async { await Share.shareXFiles([XFile(receiptFile.path)],text:'Receipt ' + order['number'].toString()); if (dc.mounted) Navigator.pop(dc); },icon:const Icon(Icons.share),label:const Text('Share receipt')),
          TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('Done')),
        ],
      ));
      if (mounted) Navigator.pop(context);
    }
  }
}

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override State<CustomersPage> createState() => _CustomersPageState();
}
class _CustomersPageState extends State<CustomersPage> {
  List<Map<String,Object?>> data = [];
  String search = '';
  Future<void> load() async { data = await AppDb.instance.rows('customers'); if (mounted) setState(() {}); }
  @override void initState() { super.initState(); load(); }
  @override
  Widget build(BuildContext c) {
    final visible = data.where((r) => (r['name'].toString()+' '+r['phone'].toString()).toLowerCase().contains(search.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Customers')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(c,MaterialPageRoute(builder: (_) => const CustomerForm())).then((_) => load()),
        icon: const Icon(Icons.add), label: const Text('Add customer')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search name or phone'),
          onChanged: (v) => setState(() => search = v))),
        Expanded(child: visible.isEmpty ? empty('No customers found.') : ListView(
          children: visible.map((r) => Card(child: ListTile(
            title: Text("${r['customer_code'] ?? 'CUS-${r['id']}'} · ${r['name']}"), subtitle: Text((r['phone']??'No phone').toString()),
            onTap: () => Navigator.push(c,MaterialPageRoute(builder: (_) => CustomerProfile(customer:r))),
          ))).toList(),
        )),
      ]),
    );
  }
}

class CustomerForm extends StatefulWidget {
  const CustomerForm({super.key});
  @override State<CustomerForm> createState()=>_CustomerFormState();
}
class _CustomerFormState extends State<CustomerForm> {
  final name=TextEditingController(),phone=TextEditingController(),address=TextEditingController(),notes=TextEditingController(),customerCode=TextEditingController(),reference=TextEditingController();
  final chest=TextEditingController(),waist=TextEditingController(),hip=TextEditingController(),length=TextEditingController(),shoulder=TextEditingController(),sleeve=TextEditingController();
  String gender='Not specified';
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Add customer')),body:ListView(padding:const EdgeInsets.all(16),children:[
    field('Full name',name),field('Mobile number',phone),field('Address',address), TextField(controller:customerCode,decoration:const InputDecoration(labelText:'Customer ID (optional)',hintText:'Leave blank to generate automatically',helperText:'Enter your own unique ID or leave blank for automatic ID.')),
    field('Reference (optional) · Kis ke reference se aya?',reference),
    const Divider(height:28),const Text('Customer measurements (optional)',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    const Text('Measurements unit: inches.'),field('Chest',chest),field('Waist',waist),field('Hip',hip),field('Length',length),field('Shoulder',shoulder),field('Sleeve',sleeve),
    DropdownButtonFormField<String>(initialValue:gender,items:['Not specified','Male','Female','Child'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>gender=v!)),
    field('Notes',notes),
    FilledButton(onPressed:()async{
      if(name.text.trim().isEmpty){await notifyUser(c,'Name is required.');return;}
      final customCode = customerCode.text.trim();
      if (customCode.isNotEmpty) {
        final duplicate = await AppDb.instance.db.query('customers', where:'customer_code=?', whereArgs:[customCode]);
        if (duplicate.isNotEmpty) { await notifyUser(c,'This Customer ID is already in use.'); return; }
      }
      final id = await AppDb.instance.add('customers',{'name':name.text,'phone':phone.text,'address':address.text,'gender':gender,'notes':notes.text,'reference':reference.text.trim()});
      final finalCode = customCode.isEmpty ? 'CUS-' + id.toString().padLeft(5,'0') : customCode;
      await AppDb.instance.db.update('customers', {'customer_code':finalCode}, where:'id=?', whereArgs:[id]);
      final md={'Chest':chest.text,'Waist':waist.text,'Hip':hip.text,'Length':length.text,'Shoulder':shoulder.text,'Sleeve':sleeve.text};
      if(md.values.any((v)=>v.trim().isNotEmpty)) await AppDb.instance.add('measurements',{'customer_id':id,'garment':'General measurements','unit':'inches','data':jsonEncode(md),'created':DateTime.now().toIso8601String()});
      if(mounted) { await notifyUser(c,'Customer saved · ID: ' + finalCode); if(mounted) Navigator.pop(c); }
    },child:const Text('Save customer')),
  ]));
}

class CustomerProfile extends StatelessWidget {
  final Map<String,Object?> customer;
  const CustomerProfile({super.key,required this.customer});
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text(customer['name'].toString())),body:ListView(children:[
    ListTile(title:Text('Phone: '+(customer['phone']??'—').toString())),
    ListTile(title:Text('Address: '+(customer['address']??'—').toString())),
    ListTile(title:const Text('Reference'),subtitle:Text((customer['reference']??'Not provided').toString())),
    const ListTile(title:Text('Measurements'),subtitle:Text('Measurement history is stored in the local database.')),
  ]));
}

class StockPage extends StatefulWidget {
  const StockPage({super.key});
  @override State<StockPage> createState()=>_StockPageState();
}
class _StockPageState extends State<StockPage>{
  List<Map<String,Object?>> rows=[];
  Future<void> load()async{rows=await AppDb.instance.rows('stock');if(mounted)setState((){});}
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext c)=>Scaffold(
    appBar:AppBar(title:const Text('Fabric and inventory')),
    floatingActionButton:FloatingActionButton.extended(
      onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const StockForm())).then((_)=>load()),
      icon:const Icon(Icons.add),label:const Text('Add stock')),
    body:rows.isEmpty?empty('Add fabric, thread, buttons and accessories.'):ListView(
      children:rows.map((r)=>Card(child:ListTile(
        title:Text(r['name'].toString()),
        subtitle:Text(r['category'].toString()+' · '+r['qty'].toString()+' '+r['unit'].toString()),
        trailing:Text((r['qty'] as num)<=(r['min_qty'] as num)?'LOW':''),
      ))).toList(),
    ),
  );
}
class StockForm extends StatefulWidget{const StockForm({super.key});@override State<StockForm> createState()=>_StockFormState();}
class _StockFormState extends State<StockForm>{
  final name=TextEditingController(),qty=TextEditingController(text:'0'),unit=TextEditingController(text:'meters'),min=TextEditingController(text:'0');
  String category='Fabric';
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(top:9),child:TextField(controller:c,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Add stock')),body:ListView(padding:const EdgeInsets.all(16),children:[
    field('Item name',name),
    DropdownButtonFormField<String>(initialValue:category,items:['Fabric','Thread','Buttons','Zippers','Needles','Lace','Lining','Embroidery','Packaging','Other'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>category=v!)),
    field('Quantity',qty),field('Unit',unit),field('Low stock level',min),
    FilledButton(onPressed:()async{
      if(name.text.trim().isEmpty)return;
      await AppDb.instance.add('stock',{'name':name.text,'category':category,'qty':double.tryParse(qty.text)??0,'unit':unit.text,'min_qty':double.tryParse(min.text)??0});
      if(mounted)Navigator.pop(c);
    },child:const Text('Save stock')),
  ]));
}

class MorePage extends StatelessWidget {
  const MorePage({super.key});
  Widget link(BuildContext c,String label,IconData icon,Widget page)=>ListTile(
    leading:Icon(icon,color:violet),title:Text(label),trailing:const Icon(Icons.chevron_right),
    onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>page)));
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Business tools')),body:ListView(children:[
    link(c,'Design recipes',Icons.design_services,const GenericPage(table:'designs',title:'Design recipes')),
    link(c,'Worker records',Icons.engineering,const GenericPage(table:'workers',title:'Workers')),
    link(c,'Payments and expenses',Icons.account_balance,const AccountsPage()),
    link(c,'Reports',Icons.bar_chart,const ReportsPage()),
    link(c,'Backup',Icons.backup,const BackupPage()),
    link(c,'Shop settings',Icons.settings,const SettingsPage()),
  ]));
}

class GenericPage extends StatefulWidget {
  final String table;final String title;
  const GenericPage({super.key,required this.table,required this.title});
  @override State<GenericPage> createState()=>_GenericPageState();
}
class _GenericPageState extends State<GenericPage>{
  List<Map<String,Object?>> rows=[];
  Future<void> load()async{rows=await AppDb.instance.rows(widget.table);if(mounted)setState((){});}
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text(widget.title)),
    floatingActionButton:FloatingActionButton.extended(
      onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>GenericForm(table:widget.table,title:widget.title))).then((_)=>load()),
      icon:const Icon(Icons.add),label:const Text('Add record')),
    body:rows.isEmpty?empty('No records saved.'):ListView(children:rows.map((r)=>ListTile(
      title:Text(r['name'].toString()),subtitle:Text((r['category']??r['role']??'').toString()),
    )).toList()));
}
class GenericForm extends StatefulWidget{
  final String table;final String title;
  const GenericForm({super.key,required this.table,required this.title});
  @override State<GenericForm> createState()=>_GenericFormState();
}
class _GenericFormState extends State<GenericForm>{
  final name=TextEditingController(),category=TextEditingController(),details=TextEditingController();
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text('Add '+widget.title)),body:ListView(padding:const EdgeInsets.all(16),children:[
    TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),
    TextField(controller:category,decoration:const InputDecoration(labelText:'Category / role')),
    TextField(controller:details,decoration:const InputDecoration(labelText:'Details')),
    FilledButton(onPressed:()async{
      if(name.text.trim().isEmpty)return;
      if(widget.table=='designs'){
        await AppDb.instance.add('designs',{'name':name.text,'category':category.text,'details':details.text});
      }else{
        await AppDb.instance.add('workers',{'name':name.text,'role':category.text,'rate':0});
      }
      if(mounted)Navigator.pop(c);
    },child:const Text('Save')),
  ]));
}

class AccountsPage extends StatefulWidget{const AccountsPage({super.key});@override State<AccountsPage> createState()=>_AccountsPageState();}
class _AccountsPageState extends State<AccountsPage>{
  double paid=0,spent=0; List<Map<String,Object?>> payments=[];
  Future<void> load()async{paid=await AppDb.instance.sum('payments');spent=await AppDb.instance.sum('expenses');payments=await AppDb.instance.rows('payments');if(mounted)setState((){});}
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Payments and expenses')),body:ListView(padding:const EdgeInsets.all(16),children:[
    stat('Payments received',money(paid),Icons.payments,Colors.green),
    const SizedBox(height:10),stat('Expenses',money(spent),Icons.money_off,Colors.red),
    const SizedBox(height:10),stat('Cash movement',money(paid-spent),Icons.analytics,navy),
    const SizedBox(height:14),
    FilledButton(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const MoneyForm(isPayment:true))).then((_)=>load()),child:const Text('Record payment')),
    OutlinedButton(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const MoneyForm(isPayment:false))).then((_)=>load()),child:const Text('Record expense')),
    const Divider(height:28),const Text('Payment history',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    ...payments.map((p)=>Card(child:ListTile(title:Text(money(p['amount'] as num)+' · ${p['kind']??''}'),subtitle:Text('${p['payer_name']??'—'} · ${p['source']??'—'} · ${dateText(p['created'])}'),trailing:IconButton(tooltip:'Share receipt again',icon:const Icon(Icons.share),onPressed:()async{final file=await createPaymentReceiptImage(p,await readSettings());await Share.shareXFiles([XFile(file.path)],text:'Payment receipt PAY-${p['id']}');})))),
  ]));
}

class MoneyForm extends StatefulWidget{final bool isPayment;const MoneyForm({super.key,required this.isPayment});@override State<MoneyForm> createState()=>_MoneyFormState();}
class _MoneyFormState extends State<MoneyForm>{
 final title=TextEditingController(),amount=TextEditingController(),payer=TextEditingController(),source=TextEditingController(),details=TextEditingController();
 String category='Other income',method='Cash',payerType='Customer';int? customerId,orderId;
 List<Map<String,Object?>> customers=[],orders=[];
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{customers=await AppDb.instance.rows('customers');orders=await AppDb.instance.rows('orders');if(mounted)setState((){});}
 List<Map<String,Object?>> get linkedOrders=>orders.where((o)=>customerId!=null&&o['customer_id']==customerId).toList();
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text(widget.isPayment?'Record payment':'Record expense')),body:ListView(padding:const EdgeInsets.all(16),children:[
 if(!widget.isPayment)TextField(controller:title,decoration:const InputDecoration(labelText:'Expense title')),
 if(widget.isPayment)...[
 const Text('Payment received from',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
 DropdownButtonFormField<String>(value:payerType,decoration:const InputDecoration(labelText:'Payer type'),items:const [DropdownMenuItem(value:'Customer',child:Text('Customer')),DropdownMenuItem(value:'Other',child:Text('Non-customer / other source'))],onChanged:(v)=>setState((){payerType=v??'Customer';customerId=null;orderId=null;payer.clear();})),
 if(payerType=='Customer')...[
 DropdownButtonFormField<int>(value:customerId,decoration:const InputDecoration(labelText:'Select customer'),items:customers.map((x)=>DropdownMenuItem(value:x['id'] as int,child:Text('${x['customer_code']??''} · ${x['name']}'))).toList(),onChanged:(v)=>setState((){customerId=v;orderId=null;if(v!=null)payer.text=customers.firstWhere((x)=>x['id']==v)['name'].toString();})),
 if(customerId!=null)DropdownButtonFormField<int>(value:orderId,decoration:const InputDecoration(labelText:'Payment kis order ki mad mein?'),items:linkedOrders.map((x)=>DropdownMenuItem(value:x['id'] as int,child:Text('${x['number']} · ${x['item']} · Balance ${money(x['balance'] as num)}'))).toList(),onChanged:(v)=>setState(()=>orderId=v)),
 if(customerId!=null&&linkedOrders.isEmpty)const Padding(padding:EdgeInsets.only(top:8),child:Text('Is customer ka koi order abhi linked nahi hai.')),
 ]else...[
 TextField(controller:payer,decoration:const InputDecoration(labelText:'Kis shakhs / idaray ne payment di?')),
 TextField(controller:source,decoration:const InputDecoration(labelText:'Payment kahan se ayi? (source / source name)')),
 ],
 TextField(controller:details,decoration:const InputDecoration(labelText:'Payment kis mad / kis kaam ke liye?')),
 ],
 TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:'Amount ('+appCurrency+')')),
 DropdownButtonFormField<String>(value:category,items:(widget.isPayment?['Order payment','Advance','Final settlement','Other income','Loan received','Capital','Other']:['Rent','Electricity','Salaries','Fabric','Accessories','Transport','Repairs','Other']).map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>category=v!)),
 DropdownButtonFormField<String>(value:method,items:['Cash','Bank','Easypaisa','JazzCash','Other'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>method=v!)),
 FilledButton(onPressed:()async{
 final value=double.tryParse(amount.text);if(value==null||value<=0){await notifyUser(c,'Enter a valid amount.');return;}
 if(widget.isPayment){
 if(payerType=='Customer'&&customerId==null){await notifyUser(c,'Please select the customer.');return;}
 if(payerType=='Customer'&&linkedOrders.isNotEmpty&&orderId==null){await notifyUser(c,'Select the order this payment belongs to.');return;}
 if(payerType=='Other'&&(payer.text.trim().isEmpty||source.text.trim().isEmpty)){await notifyUser(c,'Enter payer name and payment source.');return;}
 final id=await AppDb.instance.add('payments',{'amount':value,'method':method,'kind':category,'created':DateTime.now().toIso8601String(),'customer_id':customerId,'order_id':orderId,'payer_name':payer.text.trim(),'source':payerType=='Customer'?'Customer':source.text.trim(),'details':details.text.trim()});
 if(orderId!=null){final rows=await AppDb.instance.db.query('orders',where:'id=?',whereArgs:[orderId]);if(rows.isNotEmpty){final o=rows.first;final adv=(o['advance'] as num).toDouble()+value;final bal=((o['total'] as num).toDouble()-adv).clamp(0,double.infinity).toDouble();await AppDb.instance.db.update('orders',{'advance':adv,'balance':bal},where:'id=?',whereArgs:[orderId]);}}
 final payment=(await AppDb.instance.db.query('payments',where:'id=?',whereArgs:[id])).first;final receipt=await createPaymentReceiptImage(payment,await readSettings());
 if(mounted)await showDialog<void>(context:c,builder:(dc)=>AlertDialog(title:const Text('Payment recorded'),content:Column(mainAxisSize:MainAxisSize.min,children:[const Text('Payment receipt with shop logo has been saved on this phone.'),const SizedBox(height:10),ConstrainedBox(constraints:const BoxConstraints(maxHeight:250),child:Image.file(receipt))]),actions:[TextButton(onPressed:()async{await Share.shareXFiles([XFile(receipt.path)],text:'Payment receipt PAY-$id');},child:const Text('Share receipt')),FilledButton(onPressed:()=>Navigator.pop(dc),child:const Text('Done'))]));
 }else{if(title.text.trim().isEmpty){await notifyUser(c,'Enter expense title.');return;}await AppDb.instance.add('expenses',{'title':title.text,'category':category,'amount':value,'created':DateTime.now().toIso8601String()});}
 if(mounted)Navigator.pop(c);
 },child:const Text('Save')),
 ]));
}


class ReportsPage extends StatefulWidget{const ReportsPage({super.key});@override State<ReportsPage> createState()=>_ReportsPageState();}
class _ReportsPageState extends State<ReportsPage>{
  int count=0,delivered=0;double value=0,balance=0,paid=0,spent=0;
  Future<void> load()async{
    final os=await AppDb.instance.rows('orders');
    count=os.length;delivered=os.where((r)=>r['status']=='Delivered').length;
    value=os.fold<double>(0,(a,r)=>a+(r['total'] as num).toDouble());
    balance=os.fold<double>(0,(a,r)=>a+(r['balance'] as num).toDouble());
    paid=await AppDb.instance.sum('payments');spent=await AppDb.instance.sum('expenses');
    if(mounted)setState((){});
  }
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Reports')),body:ListView(padding:const EdgeInsets.all(16),children:[
    stat('Order value',money(value),Icons.receipt,violet),
    const SizedBox(height:8),stat('Payments',money(paid),Icons.payments,Colors.green),
    const SizedBox(height:8),stat('Outstanding',money(balance),Icons.account_balance_wallet,Colors.orange),
    const SizedBox(height:8),stat('Expenses',money(spent),Icons.money_off,Colors.red),
    const SizedBox(height:8),stat('Cash movement',money(paid-spent),Icons.analytics,navy),
    ListTile(title:const Text('All orders'),trailing:Text(count.toString())),
    ListTile(title:const Text('Delivered'),trailing:Text(delivered.toString())),
  ]));
}

class BackupPage extends StatelessWidget{
  const BackupPage({super.key});
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Backup')),body:Padding(padding:const EdgeInsets.all(18),child:Column(children:[
    const Icon(Icons.backup,size:64,color:violet),
    const Text('Create a portable JSON backup of local shop data.'),
    const SizedBox(height:18),
    FilledButton.icon(onPressed:()async{
      final tables=['customers','orders','stock','measurements','payments','expenses','designs','workers','settings'];
      final data=<String,dynamic>{'app':'Tailor Master Pro','version':1,'tables':<String,dynamic>{}};
      for(final table in tables){data['tables'][table]=await AppDb.instance.rows(table);}
      final dir=await getApplicationDocumentsDirectory();
      final file=File(p.join(dir.path,'tailor_backup_'+DateFormat('yyyyMMdd_HHmm').format(DateTime.now())+'.json'));
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
      await Share.shareXFiles([XFile(file.path)],text:'Tailor Master Pro backup');
    },icon:const Icon(Icons.upload_file),label:const Text('Create and share backup')),
    const SizedBox(height:10),
    const Text('Restore/import is not enabled in this initial build. Store backups safely.'),
  ])));
}

class SettingsPage extends StatefulWidget{const SettingsPage({super.key});@override State<SettingsPage> createState()=>_SettingsPageState();}
class _SettingsPageState extends State<SettingsPage>{
  final shop=TextEditingController(),phone=TextEditingController(),address=TextEditingController();
  String? logoPath;
  String currency='PKR', language='English', theme='Light';
  Future<void> pickLogo() async {
    final picked = await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:85);
    if (picked == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final ext = p.extension(picked.path).isEmpty ? '.jpg' : p.extension(picked.path);
    final target = p.join(dir.path,'shop_logo$ext');
    await File(picked.path).copy(target);
    await AppDb.instance.db.insert('settings',{'key':'logo_path','value':target},conflictAlgorithm:ConflictAlgorithm.replace);
    if (mounted) setState(()=>logoPath=target);
  }
  Future<void> load()async{
    final rows=await AppDb.instance.rows('settings');
    final values={for(final row in rows)row['key']:row['value']};
    shop.text=(values['shop']??'Tailor Master Pro').toString();
    phone.text=(values['phone']??'').toString();
    address.text=(values['address']??'').toString();
    logoPath=values['logo_path']?.toString();
    currency=(values['currency']??'PKR').toString();
    language=(values['language']??'English').toString();
    theme=(values['theme']??'Light').toString();
    if (mounted) setState(() {});
  }
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Shop settings')),body:ListView(padding:const EdgeInsets.all(16),children:[
    if (logoPath != null && File(logoPath!).existsSync()) Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Image.file(File(logoPath!),height:110,fit:BoxFit.contain)),
    OutlinedButton.icon(onPressed:pickLogo,icon:const Icon(Icons.image),label:const Text('Choose shop logo')),
    TextField(controller:shop,decoration:const InputDecoration(labelText:'Shop name')),
    TextField(controller:phone,decoration:const InputDecoration(labelText:'Phone / WhatsApp')),
    TextField(controller:address,decoration:const InputDecoration(labelText:'Address')),
    const Divider(height:32),
    const Text('App preferences',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    const SizedBox(height:8),
    DropdownButtonFormField<String>(value:language,decoration:const InputDecoration(labelText:'Language'),items:['English','Urdu','Arabic'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>language=v??'English')),
    const SizedBox(height:12),
    DropdownButtonFormField<String>(value:currency,decoration:const InputDecoration(labelText:'Currency'),items:['PKR','USD','EUR','GBP','AED','SAR','INR'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>currency=v??'PKR')),
    const SizedBox(height:12),
    DropdownButtonFormField<String>(value:theme,decoration:const InputDecoration(labelText:'Appearance'),items:['Light','Dark'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>theme=v??'Light')),
    const SizedBox(height:8),
    FilledButton(onPressed:()async{
      final values={'shop':shop.text,'phone':phone.text,'address':address.text,'currency':currency,'language':language,'theme':theme};
      await AppDb.instance.db.delete('settings',where:'key IN (?,?,?,?,?)',whereArgs:['board_text','board_image','board_size','board_color','board_text_color']);
      for(final e in values.entries){await AppDb.instance.db.insert('settings',{'key':e.key,'value':e.value},conflictAlgorithm:ConflictAlgorithm.replace);}
      appCurrency=currency; appLanguage=language; appThemeMode.value=theme=='Dark'?ThemeMode.dark:ThemeMode.light;
      if(mounted) { await notifyUser(c,'Settings saved successfully.'); setState((){}); }
    },child:const Text('Save settings')),
  ]));
}
