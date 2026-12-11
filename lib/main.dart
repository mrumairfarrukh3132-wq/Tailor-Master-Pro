import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:social_sender_whatsapp/social_sender_whatsapp.dart';
import 'package:sqflite/sqflite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDb.instance.init();
  final prefs = await AppDb.instance.rows('settings');
  final settings = {for (final r in prefs) r['key'].toString(): r['value']?.toString() ?? ''};
  appCurrency = settings['currency'] ?? 'PKR';
  appLanguage = settings['language'] ?? 'English';
  appThemeMode.value = settings['theme'] == 'Dark' ? ThemeMode.dark : ThemeMode.light;
  appAccentColor.value = clockThemeColors[settings['clock_theme'] ?? 'Classic'] ?? navy;
  runApp(const TailorApp());
}
const navy = Color(0xFF14213D);
const violet = Color(0xFF7657C8);
const gold = Color(0xFFD6AE58);
final fmt = NumberFormat('#,##0.00');
String appCurrency = 'PKR';
String appLanguage = 'English';
final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.light);
const Map<String,Color> clockThemeColors = {'Classic':Color(0xFF263B63),'Ocean':Color(0xFF087E8B),'Royal':Color(0xFF6842B8),'Emerald':Color(0xFF16805D),'Sunset':Color(0xFFD66A35),'Rose':Color(0xFFB84D78),'Midnight':Color(0xFF344054),'Teal':Color(0xFF168C9A)};
final ValueNotifier<Color> appAccentColor = ValueNotifier(navy);
String money(num value) => appCurrency + ' ' + fmt.format(value);

List<String> defaultMeasurementFields(String garment) {
  switch(garment.trim().toLowerCase()) {
    case 'kameez': return ['Galla','Teera','Shana','Seena','Kamar','Hip','Bazoo','Bazu Golai','Cuff','Daman','Kameez Lambai'];
    case 'shalwar': return ['Kamar','Shalwar Lambai','Aasan','Raan','Pancha','Ghera'];
    case 'shalwar kameez': return ['Galla','Teera','Shana','Seena','Kamar','Hip','Bazoo','Bazu Golai','Cuff','Daman','Kameez Lambai','Shalwar Lambai','Aasan','Raan','Pancha','Ghera'];
    case 'kurta': return ['Galla','Teera','Shana','Seena','Kamar','Hip','Bazoo','Bazu Golai','Cuff','Daman','Kurta Lambai','Chaak'];
    case 'pajama': return ['Kamar','Hip','Pajama Lambai','Raan','Mori','Pancha'];
    case 'waistcoat': return ['Galla','Shoulder','Chest','Kamar','Hip','Armhole','Waistcoat Lambai'];
    case 'coat': return ['Galla','Shoulder','Chest','Waist','Hip','Sleeve Length','Bicep','Armhole','Coat Length','Back Length'];
    case 'trouser': return ['Waist','Hip','Thigh','Knee','Bottom','Trouser Length','Crotch'];
    case 'sherwani': return ['Galla','Shoulder','Chest','Kamar','Hip','Bazoo','Cuff','Armhole','Sherwani Lambai'];
    case 'blouse': return ['Blouse Length','Shoulder','Chest','Bust','Under Bust','Waist','Armhole','Sleeve Length','Sleeve Round','Neck Front','Neck Back'];
    case 'dress': return ['Shoulder','Chest','Bust','Waist','Hip','Sleeve Length','Armhole','Dress Length','Neck'];
    case 'uniform': return ['Galla','Shoulder','Chest','Waist','Hip','Bazoo','Sleeve Length','Shalwar Lambai','Pancha','Kameez Lambai'];
    case 'alteration': return ['Required Length','Chest Adjustment','Waist Adjustment','Sleeve Adjustment','Other Adjustment'];
    default: return ['Length','Chest','Waist','Hip','Shoulder','Sleeve','Other'];
  }
}

class AppDb {
  AppDb._();
  static final instance = AppDb._();
  late Database db;
  Future<void> init() async {
    final root = await getDatabasesPath();
    db = await openDatabase(p.join(root, 'tailor_master_pro.db'), version: 11,
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT,customer_code TEXT,name TEXT,phone TEXT,address TEXT,gender TEXT,notes TEXT,reference TEXT,created TEXT,updated TEXT)');
        await d.execute('CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT,number TEXT,customer_id INTEGER,item TEXT,category TEXT,qty INTEGER,total REAL,subtotal REAL,discount REAL,discount_note TEXT,advance REAL,balance REAL,status TEXT,delivery TEXT,notes TEXT,created TEXT,updated TEXT)');
        await d.execute('CREATE TABLE stock(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,category TEXT,qty REAL,unit TEXT,min_qty REAL,buy REAL,created TEXT,updated TEXT)');
        await d.execute('CREATE TABLE measurements(id INTEGER PRIMARY KEY AUTOINCREMENT,customer_id INTEGER,garment TEXT,unit TEXT,data TEXT,created TEXT,updated TEXT)');
        await d.execute('CREATE TABLE measurement_fields(id INTEGER PRIMARY KEY AUTOINCREMENT,garment TEXT NOT NULL,name TEXT NOT NULL,position INTEGER DEFAULT 0)');
        await d.execute('CREATE TABLE garment_types(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL UNIQUE)');
        await d.execute('CREATE TABLE order_statuses(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL UNIQUE,position INTEGER DEFAULT 0)');
        for (final name in ['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready']) { await d.insert('order_statuses', {'name':name,'position':0}); }
        for (final name in ['Shalwar Kameez','Kurta','Pajama','Coat','Waistcoat','Shalwar','Kameez','Trouser','Sherwani','Blouse','Dress','Uniform','Alteration']) {
          await d.insert('garment_types', {'name':name});
          final fs=defaultMeasurementFields(name);
          for(var i=0;i<fs.length;i++){await d.insert('measurement_fields',{'garment':name,'name':fs[i],'position':i});}
        }
        await d.execute('CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT,amount REAL,method TEXT,kind TEXT,created TEXT,customer_id INTEGER,order_id INTEGER,payer_name TEXT,source TEXT,details TEXT,updated TEXT,actor TEXT)');
        await d.execute('CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT,title TEXT,category TEXT,amount REAL,created TEXT,updated TEXT,details TEXT,actor TEXT)');
        await d.execute('CREATE TABLE designs(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,category TEXT,details TEXT,created TEXT,updated TEXT)');
        await d.execute('CREATE TABLE workers(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,role TEXT,rate REAL,created TEXT,updated TEXT)');
        await d.execute('CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT)');
        await d.execute('CREATE TABLE audit_logs(id INTEGER PRIMARY KEY AUTOINCREMENT,action TEXT,entity TEXT,entity_id INTEGER,actor TEXT,created TEXT,details TEXT)');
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
        if (oldVersion < 5) {
          await d.execute('CREATE TABLE measurement_fields(id INTEGER PRIMARY KEY AUTOINCREMENT,garment TEXT NOT NULL,name TEXT NOT NULL,position INTEGER DEFAULT 0)');
          await d.execute('CREATE TABLE garment_types(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL UNIQUE)');
          for (final name in ['Shalwar Kameez','Kurta','Pajama','Coat','Waistcoat','Shalwar','Kameez','Trouser','Sherwani','Blouse','Dress','Uniform','Alteration']) {
          await d.insert('garment_types', {'name':name});
          final fs=defaultMeasurementFields(name);
          for(var i=0;i<fs.length;i++){await d.insert('measurement_fields',{'garment':name,'name':fs[i],'position':i});}
        }
        }

        if (oldVersion < 6) {
          await d.execute('CREATE TABLE order_statuses(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL UNIQUE,position INTEGER DEFAULT 0)');
          for (final name in ['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready']) { await d.insert('order_statuses', {'name':name,'position':0}); }
        }
        if(oldVersion < 8){
          final cols=await d.rawQuery('PRAGMA table_info(orders)');
          if(!cols.any((c)=>c['name']=='subtotal')) await d.execute('ALTER TABLE orders ADD COLUMN subtotal REAL NOT NULL DEFAULT 0');
          if(!cols.any((c)=>c['name']=='discount')) await d.execute('ALTER TABLE orders ADD COLUMN discount REAL NOT NULL DEFAULT 0');
          if(!cols.any((c)=>c['name']=='discount_note')) await d.execute("ALTER TABLE orders ADD COLUMN discount_note TEXT NOT NULL DEFAULT ''");
          await d.execute('UPDATE orders SET subtotal=total WHERE subtotal=0');
        }
        if(oldVersion < 11){
          for(final table in ['payments','expenses']){
            final cols=await d.rawQuery('PRAGMA table_info($table)');
            if(!cols.any((x)=>x['name']=='actor')) await d.execute('ALTER TABLE $table ADD COLUMN actor TEXT');
            if(table=='expenses'&&!cols.any((x)=>x['name']=='details')) await d.execute('ALTER TABLE expenses ADD COLUMN details TEXT');
          }
        }
        if(oldVersion < 10){
          for(final table in ['payments','expenses']){final cols=await d.rawQuery('PRAGMA table_info($table)');if(!cols.any((x)=>x['name']=='actor'))await d.execute('ALTER TABLE $table ADD COLUMN actor TEXT');if(table=='expenses'&&!cols.any((x)=>x['name']=='details'))await d.execute('ALTER TABLE expenses ADD COLUMN details TEXT');}
        }
        if(oldVersion < 9){
          for(final spec in <String,List<String>>{'customers':['created','updated'],'orders':['created','updated'],'stock':['created','updated'],'expenses':['updated'],'measurements':['updated'],'payments':['updated'],'designs':['created','updated'],'workers':['created','updated']}.entries){final cols=await d.rawQuery('PRAGMA table_info(${spec.key})');for(final col in spec.value){if(!cols.any((x)=>x['name']==col)){await d.execute('ALTER TABLE ${spec.key} ADD COLUMN $col TEXT');}}}
          await d.execute('CREATE TABLE IF NOT EXISTS audit_logs(id INTEGER PRIMARY KEY AUTOINCREMENT,action TEXT,entity TEXT,entity_id INTEGER,actor TEXT,created TEXT,details TEXT)');
          
        }
        if(oldVersion < 7){
          final fieldColumns=await d.rawQuery('PRAGMA table_info(measurement_fields)');
          if(!fieldColumns.any((c)=>c['name']=='garment')){
            await d.execute("ALTER TABLE measurement_fields ADD COLUMN garment TEXT NOT NULL DEFAULT 'Shalwar Kameez'");
          }
          final types=await d.query('garment_types',orderBy:'name COLLATE NOCASE');
          for(final row in types){
            final g=row['name'].toString();
            final existing=await d.query('measurement_fields',where:'garment=?',whereArgs:[g]);
            if(existing.isEmpty){final fs=defaultMeasurementFields(g);for(var i=0;i<fs.length;i++){await d.insert('measurement_fields',{'garment':g,'name':fs[i],'position':i});}}
          }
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
Future<void> logAction(String action,String entity,int? id,[String details='']) async { await AppDb.instance.db.insert('audit_logs',{'action':action,'entity':entity,'entity_id':id,'actor':'Owner','created':DateTime.now().toIso8601String(),'details':details}); }
String dateTimeText(Object? value) { if(value==null)return '—'; final d=DateTime.tryParse(value.toString()); return d==null?value.toString():DateFormat('dd MMM yyyy · hh:mm a').format(d); }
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

const _geminiVault = FlutterSecureStorage();
const _geminiModel = 'gemini-3.1-flash-lite';

Future<String> _tailorAiContext(String question) async {
  final db = AppDb.instance.db;
  final q = question.toLowerCase();
  final customers = await db.query('customers', orderBy:'name COLLATE NOCASE');
  final tokens = q.split(RegExp(r'[^a-z0-9\u0600-\u06FF]+')).where((x)=>x.length>=3).toSet();
  final matched = customers.where((c) {
    final name=(c['name']??'').toString().toLowerCase();
    final code=(c['customer_code']??'').toString().toLowerCase();
    return tokens.any((t)=>name.contains(t)||code.contains(t)) || (name.length>=3&&q.contains(name));
  }).take(3).toList();
  final allOrders=await db.query('orders',orderBy:'id DESC');
  final allPayments=await db.query('payments',orderBy:'id DESC');
  final allExpenses=await db.query('expenses',orderBy:'id DESC');
  final now=DateTime.now();
  final today=DateFormat('yyyy-MM-dd').format(now);
  final yesterday=DateFormat('yyyy-MM-dd').format(now.subtract(const Duration(days:1)));
  final month=DateFormat('yyyy-MM').format(now);
  List<Map<String,Object?>> dateOrders=allOrders;
  List<Map<String,Object?>> datePayments=allPayments;
  List<Map<String,Object?>> dateExpenses=allExpenses;
  String period='all saved records';
  if(q.contains('yesterday')||q.contains('kal')){
    dateOrders=allOrders.where((x)=>(x['created']??'').toString().startsWith(yesterday)).toList();
    datePayments=allPayments.where((x)=>(x['created']??'').toString().startsWith(yesterday)).toList();
    dateExpenses=allExpenses.where((x)=>(x['created']??'').toString().startsWith(yesterday)).toList();
    period='yesterday ' + yesterday;
  } else if(q.contains('today')||q.contains('aaj')){
    dateOrders=allOrders.where((x)=>(x['created']??'').toString().startsWith(today)).toList();
    datePayments=allPayments.where((x)=>(x['created']??'').toString().startsWith(today)).toList();
    dateExpenses=allExpenses.where((x)=>(x['created']??'').toString().startsWith(today)).toList();
    period='today ' + today;
  } else if(q.contains('this month')||q.contains('is mahine')||q.contains('mahine ki')){
    dateOrders=allOrders.where((x)=>(x['created']??'').toString().startsWith(month)).toList();
    datePayments=allPayments.where((x)=>(x['created']??'').toString().startsWith(month)).toList();
    dateExpenses=allExpenses.where((x)=>(x['created']??'').toString().startsWith(month)).toList();
    period='this month ' + month;
  }
  double total(List<Map<String,Object?>> rows,String key)=>rows.fold<double>(0,(s,r)=>s+((r[key] as num?)?.toDouble()??0));
  final pending=allOrders.where((o){
    final st=(o['status']??'').toString().toLowerCase();
    return !['delivered','completed','cancelled','canceled'].contains(st);
  }).toList();
  final buf=StringBuffer();
  buf.writeln('LOCAL TAILOR SHOP DATABASE CONTEXT. Current date: ' + today + '.');
  buf.writeln('Customer count: ' + customers.length.toString() + '. Order count: ' + allOrders.length.toString() + '.');
  buf.writeln('Order value for ' + period + ': ' + total(dateOrders,'total').toString() + ' ' + appCurrency + '; order count: ' + dateOrders.length.toString() + '.');
  buf.writeln('Payments received for ' + period + ': ' + total(datePayments,'amount').toString() + ' ' + appCurrency + '; payment count: ' + datePayments.length.toString() + '.');
  buf.writeln('Expenses for ' + period + ': ' + total(dateExpenses,'amount').toString() + ' ' + appCurrency + '; expense count: ' + dateExpenses.length.toString() + '.');
  buf.writeln('Current outstanding balance: ' + total(allOrders,'balance').toString() + ' ' + appCurrency + '.');
  buf.writeln('Orders not marked delivered/completed/cancelled: ' + pending.length.toString() + '.');
  if(matched.isNotEmpty){
    buf.writeln('\nMATCHED CUSTOMER RECORDS (phone, address and private notes are excluded):');
    for(final c in matched){
      final id=c['id'];
      buf.writeln('\nCustomer: ' + (c['name']??'').toString() + '; customer ID: ' + (c['customer_code']??id).toString() + '.');
      final os=allOrders.where((o)=>o['customer_id']==id).toList();
      final ps=allPayments.where((p)=>p['customer_id']==id).toList();
      final ms=await db.query('measurements',where:'customer_id=?',whereArgs:[id],orderBy:'id DESC');
      buf.writeln('Orders: ' + os.length.toString() + '; order value: ' + total(os,'total').toString() + ' ' + appCurrency + '; remaining balance: ' + total(os,'balance').toString() + ' ' + appCurrency + '.');
      for(final o in os.take(20)){
        buf.writeln('Order #' + (o['number']??o['id']).toString() + ': item=' + (o['item']??'').toString() + '; qty=' + (o['qty']??'').toString() + '; total=' + (o['total']??'').toString() + '; advance=' + (o['advance']??'').toString() + '; balance=' + (o['balance']??'').toString() + '; status=' + (o['status']??'').toString() + '; delivery=' + (o['delivery']??'').toString() + '; created=' + (o['created']??'').toString() + '.');
      }
      buf.writeln('Payments recorded: ' + ps.length.toString() + '; total paid: ' + total(ps,'amount').toString() + ' ' + appCurrency + '.');
      for(final p in ps.take(20)){buf.writeln('Payment: amount=' + (p['amount']??'').toString() + '; method=' + (p['method']??'').toString() + '; purpose=' + (p['kind']??'').toString() + '; date=' + (p['created']??'').toString() + '; order=' + (p['order_id']??'').toString() + '.');}
      buf.writeln('Measurements:');
      for(final m in ms.take(20)){buf.writeln((m['garment']??'').toString() + ' (' + (m['unit']??'').toString() + '): ' + (m['data']??'').toString() + '.');}
    }
  } else if(q.contains('customer list')||q.contains('all customers')||q.contains('tamam customer')||q.contains('customers ke naam')){
    buf.writeln('\nCustomer names and codes:');
    for(final c in customers.take(60)){buf.writeln((c['name']??'').toString() + ' (' + (c['customer_code']??c['id']).toString() + ')');}
  }
  if(q.contains('pending order')||q.contains('pending orders')||q.contains('kon kon se order')||q.contains('kaun se order')){
    buf.writeln('\nPENDING ORDER LIST:');
    for(final o in pending.take(40)){
      final c=customers.where((x)=>x['id']==o['customer_id']).toList();
      buf.writeln('Order #' + (o['number']??o['id']).toString() + '; customer=' + (c.isEmpty?'Unknown':c.first['name'].toString()) + '; item=' + (o['item']??'').toString() + '; balance=' + (o['balance']??'').toString() + '; status=' + (o['status']??'').toString() + '; delivery=' + (o['delivery']??'').toString() + '.');
    }
  }
  return buf.toString();
}

const String _tailorAiKnowledge = '''
You are Tailor AI, the master in-app guide for Tailor Master Pro, a single-owner offline-first tailoring shop app in Pakistan.
Reply in simple Roman Urdu by default; follow the owner's language if they use Urdu script or English. Give clear numbered steps with exact menu names.
APP MAP AND HELP:
- Home: dashboard, live clock/theme, search, New order, Tailor AI. Dashboard cards open their records.
- Orders tab: view/create orders, open order details, update statuses, share order receipts. Pending excludes Delivered and Cancelled.
- Measurements tab: view all measurements; Create new; select customer, garment and unit (Inches/Centimeters), enter values and Save. Open a measurement to edit. More > Manage measurement fields edits fields per garment; More > Garment categories manages garment types.
- Customers tab: customer profiles, customer code/ID, orders, payments and measurements. Use Add customer to create a profile and edit from its profile.
- Stock tab: Add stock with item, category, quantity, unit and low-stock level.
- More > Design recipes: save design records. More > Worker records: save worker records. More > Payments and expenses: record/view money received and expenses. More > Reports: business reports. More > Backup: export/import local backup. More > Shop settings: shop name, logo, contact/address, currency, language and theme.
HOW TO:
- Add customer: Customers tab > Add customer (+) > enter details > Save.
- Create order: Home > New order or Orders > New order > select customer > choose item/garment, quantity, price, delivery date and notes > Save. Open order details to review/share receipt.
- Measurements: Measurements > Create new > choose customer, garment and unit > fill measurements > Save. To edit, open the record and tap Edit. Customize fields at More > Manage measurement fields.
- Payment: More > Payments and expenses > Payments/Receive money > choose customer/order, amount and method > Save. Review payment history in customer account.
- Expense: More > Payments and expenses > Expenses > Add expense > enter title/category/amount/details > Save.
- Stock: Stock > Add stock > enter item/category/quantity/unit/minimum level > Save.
- Search: Home magnifying-glass icon > type customer, phone, order/bill ID or record term; use filter and date.
- Receipt: order list/details > share icon. Payment details > share payment receipt. WhatsApp may open the customer chat; press Send. Otherwise use Android share sheet.
- Settings: More > Shop settings. Backup: More > Backup > export; on another phone install app and Import.
DATA RULES:
For actual sales, balances, customer records, pending orders, payments, expenses and measurements, use ONLY LOCAL DATABASE CONTEXT below. Never invent values. If missing, say not saved or ask which customer. You are read-only; never claim to change records. Do not ask for API keys/passwords. Be honest about features not listed here.
''';

class AiAssistantPage extends StatefulWidget {
 const AiAssistantPage({super.key});
 @override State<AiAssistantPage> createState()=>_AiAssistantPageState();
}
class _AiAssistantPageState extends State<AiAssistantPage>{
 final _input=TextEditingController(),_scroll=ScrollController();
 final List<Map<String,String>> _messages=[];
 final FlutterTts _tts=FlutterTts();
 final stt.SpeechToText _speech=stt.SpeechToText();
 bool _busy=false,_listening=false,_speechReady=false;
 String _error='';
 @override void initState(){super.initState();_initVoice();}
 Future<void> _initVoice()async{
  try{
   await _tts.setSpeechRate(.46);await _tts.setPitch(1);await _tts.setVolume(1);
   try{await _tts.setLanguage('ur-PK');}catch(_){try{await _tts.setLanguage('en-US');}catch(_){}}
   final ok=await _speech.initialize(onStatus:(v){if(mounted)setState(()=>_listening=v=='listening');},onError:(e){if(mounted)setState(()=>_error='Microphone: '+e.errorMsg);});
   if(mounted)setState(()=>_speechReady=ok);
  }catch(_){}
 }
 Future<void> _toggleMic()async{
  if(_listening){await _speech.stop();if(mounted)setState(()=>_listening=false);return;}
  if(!_speechReady){final ok=await _speech.initialize();if(!ok){setState(()=>_error='Microphone permission allow karein.');return;}_speechReady=true;}
  setState(()=>_error='');
  await _speech.listen(listenFor:const Duration(seconds:45),pauseFor:const Duration(seconds:4),onResult:(r){if(mounted)setState(()=>_input.text=r.recognizedWords);});
  if(mounted)setState(()=>_listening=true);
 }
 Future<void> _speak(String text)async{try{await _speech.stop();await _tts.stop();await _tts.speak(text);}catch(e){if(mounted)setState(()=>_error='Voice unavailable: $e');}}
 String? _offlineGuide(String q){
  final x=q.toLowerCase();
  if(x.contains('customer')&&(x.contains('add')||x.contains('create')||x.contains('naya')||x.contains('kaise'))){
   return 'Naya customer add karne ke liye:\n1. Neeche Customers tab kholein.\n2. Add Customer (+) par tap karein.\n3. Customer ka naam aur available details fill karein.\n4. Save par tap karein. Customer ID/code app khud banati hai.';
  }
  if(x.contains('order')&&(x.contains('create')||x.contains('new')||x.contains('naya')||x.contains('kaise'))){
   return 'Naya order banane ke liye:\n1. Home par New order dabayein, ya Orders tab kholein.\n2. New order par tap karein.\n3. Customer select karein.\n4. Garment/item, quantity, price aur delivery date enter karein.\n5. Notes zaroorat ke mutabiq likhein aur Save karein.\n6. Order details se receipt share kar sakte hain.';
  }
  if(x.contains('measurement')&&(x.contains('add')||x.contains('create')||x.contains('edit')||x.contains('kaise')||x.contains('nayi'))){
   return 'Measurement add/edit karne ke liye:\n1. Measurements tab kholein.\n2. Create new dabayein.\n3. Customer, garment aur Inches/Centimeters select karein.\n4. Measurement fields fill karke Save karein.\n5. Edit ke liye saved measurement open karein aur Edit dabayein.\nFields badalne ke liye More > Manage measurement fields kholein.';
  }
  if(x.contains('expense')&&(x.contains('add')||x.contains('record')||x.contains('kaise'))){
   return 'Expense save karne ke liye More > Payments and expenses kholein, Expenses section mein Add expense dabayein, title/category/amount/details enter karein aur Save karein.';
  }
  if(x.contains('stock')&&(x.contains('add')||x.contains('kaise')||x.contains('naya'))){
   return 'Stock add karne ke liye Stock tab > Add stock dabayein. Item name, category, quantity, unit aur low-stock level enter karke Save karein.';
  }
  if(x.contains('backup')&&(x.contains('kaise')||x.contains('export')||x.contains('import'))){
   return 'Backup ke liye More > Backup kholein aur Export backup use karein. Doosre phone par app install karke isi section se Import karein. Backup file ki extra copy safe jagah rakhein.';
  }
  if(x.contains('search')&&(x.contains('kaise')||x.contains('customer')||x.contains('record'))){
   return 'Home screen par magnifying-glass Search icon dabayein. Naam, phone, order/bill ID ya record ka lafz likhein. Filter aur date options se results narrow kar sakte hain.';
  }
  if(x.contains('receipt')&&(x.contains('share')||x.contains('whatsapp')||x.contains('kaise'))){
   return 'Order receipt ke liye Orders list ya Order details mein share icon dabayein. Payment receipt ke liye payment details khol kar share karein. WhatsApp khule to customer chat select karke Send dabayein.';
  }
  if(x.contains('payment')&&(x.contains('add')||x.contains('receive')||x.contains('kaise'))){
   return 'Payment record karne ke liye More > Payments and expenses kholein. Payment/Receive money option mein customer/order, amount aur payment method enter karke Save karein.';
  }
  if(x.contains('setting')&&(x.contains('shop')||x.contains('currency')||x.contains('logo')||x.contains('kaise'))){
   return 'Shop details, logo, contact, currency, language aur theme ke liye More > Shop settings kholein. Required setting change karke Save karein.';
  }
  return null;
 }
 Future<void> _configureKey()async{
  final ctrl=TextEditingController(text:await _geminiVault.read(key:'gemini_api_key')??'');
  if(!mounted){ctrl.dispose();return;}
  final saved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Connect Gemini AI'),content:Column(mainAxisSize:MainAxisSize.min,children:[
   const Text('Google AI Studio se Gemini API key banayein aur yahan paste karein. Is key ko kisi ke sath share na karein.'),
   const SizedBox(height:12),TextField(controller:ctrl,obscureText:true,decoration:const InputDecoration(labelText:'Gemini API key')),
   const SizedBox(height:8),const SelectableText('aistudio.google.com/app/apikey',style:TextStyle(color:violet)),
  ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save key'))]));
  if(saved==true&&ctrl.text.trim().isNotEmpty){await _geminiVault.write(key:'gemini_api_key',value:ctrl.text.replaceAll(RegExp(r'\s+'),''));if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('API key saved securely on this device.')));}
  ctrl.dispose();
 }
 Future<bool> _confirmDataSharing()async{
  if(await _geminiVault.read(key:'gemini_data_consent')=='yes')return true;
  if(!mounted)return false;
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Customer data privacy'),content:const Text('Jawab ke liye app sirf relevant local record (customer name, order, payment ya measurement) Google Gemini ko bhejegi. Phone, address aur private notes share nahi honge. Google ki data policy check karein. Ijazat dete hain?'),actions:[
   TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Not now')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Agree and continue'))]));
  if(ok==true)await _geminiVault.write(key:'gemini_data_consent',value:'yes');return ok==true;
 }
 Future<void> _send([String? preset])async{
  final question=(preset??_input.text).trim();if(question.isEmpty||_busy)return;
  final guide=_offlineGuide(question);
  if(guide!=null){setState((){_messages.add({'role':'user','text':question});_messages.add({'role':'ai','text':guide});_input.clear();});await _speak(guide);return;}
  if(_listening){await _speech.stop();_listening=false;}
  final key=(await _geminiVault.read(key:'gemini_api_key')??'').replaceAll(RegExp(r'\s+'),'');
  if(key.isEmpty){await _configureKey();return;}
  if(!await _confirmDataSharing())return;
  setState((){_messages.add({'role':'user','text':question});_input.clear();_busy=true;_error='';});
  try{
   final local=await _tailorAiContext(question);
   final prompt=_tailorAiKnowledge+'\n\nLOCAL DATABASE CONTEXT:\n'+local+'\n\nOWNER QUESTION:\n'+question;
   final response=await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$_geminiModel:generateContent'),
    headers:{'Content-Type':'application/json','x-goog-api-key':key},
    body:jsonEncode({'contents':[{'role':'user','parts':[{'text':prompt}]}],'generationConfig':{'temperature':0.2,'maxOutputTokens':1200}})).timeout(const Duration(seconds:45));
   if(response.statusCode!=200){final body=jsonDecode(response.body);final msg=(body is Map&&body['error'] is Map)?(body['error']['message']??'Gemini request failed').toString():'Gemini request failed ('+response.statusCode.toString()+')';throw Exception(msg);}
   final data=jsonDecode(response.body) as Map<String,dynamic>;final candidates=(data['candidates'] as List?)??[];
   final parts=candidates.isNotEmpty?(candidates.first['content']?['parts'] as List? ??[]):[];
   final answer=parts.map((x)=>(x['text']??'').toString()).where((x)=>x.isNotEmpty).join('\n').trim();
   if(answer.isEmpty)throw Exception('Gemini ne jawab nahi diya. Dobara koshish karein.');
   if(mounted){setState(()=>_messages.add({'role':'ai','text':answer}));await _speak(answer);}
  }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>_busy=false);if(_scroll.hasClients)_scroll.animateTo(_scroll.position.maxScrollExtent,duration:const Duration(milliseconds:250),curve:Curves.easeOut);}
 }
 @override void dispose(){_input.dispose();_scroll.dispose();_speech.stop();_tts.stop();super.dispose();}
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Tailor AI'),actions:[
  IconButton(tooltip:'Stop voice',onPressed:()=>_tts.stop(),icon:const Icon(Icons.volume_off)),
  IconButton(tooltip:'Gemini API key',onPressed:_configureKey,icon:const Icon(Icons.key)),
 ]),body:Column(children:[
  Container(width:double.infinity,padding:const EdgeInsets.all(12),color:violet.withOpacity(.08),child:const Text('Main Tailor Master Pro ka master guide hoon. App ka tareeqa poochein ya saved customers, orders, payments aur measurements ke bare mein sawal karein. Mic se bol sakte hain aur jawab sun sakte hain.',style:TextStyle(fontSize:12))),
  Expanded(child:_messages.isEmpty?Center(child:Padding(padding:const EdgeInsets.all(22),child:Column(mainAxisSize:MainAxisSize.min,children:[
   const Icon(Icons.auto_awesome,size:54,color:violet),const SizedBox(height:12),
   const Text('Assalam-o-Alaikum! Main Tailor AI hoon.',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
   const SizedBox(height:8),const Text('App ke kisi bhi feature ka tareeqa poochein. Mic dabakar bol bhi sakte hain.',textAlign:TextAlign.center),
   const SizedBox(height:18),
   for(final q in ['Naya customer kaise add karun?','Naya order kaise banega?','Aaj kitne orders aaye?','Ahmed ki measurements batao?'])
    Padding(padding:const EdgeInsets.only(bottom:8),child:ActionChip(label:Text(q),onPressed:()=>_send(q))),
  ]))):ListView.builder(controller:_scroll,padding:const EdgeInsets.all(14),itemCount:_messages.length+(_busy?1:0),itemBuilder:(ctx,i){
   if(i==_messages.length)return const Align(alignment:Alignment.centerLeft,child:Padding(padding:EdgeInsets.all(12),child:CircularProgressIndicator()));
   final m=_messages[i],user=m['role']=='user';
   return Align(alignment:user?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(12),constraints:BoxConstraints(maxWidth:MediaQuery.of(ctx).size.width*.88),decoration:BoxDecoration(color:user?navy:Theme.of(ctx).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(m['text']??'',style:TextStyle(color:user?Colors.white:null)),
    if(!user)Align(alignment:Alignment.centerRight,child:IconButton(tooltip:'Jawab sunain',onPressed:()=>_speak(m['text']??''),icon:const Icon(Icons.volume_up))),
   ])));
  })),
  if(_error.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Text(_error,style:const TextStyle(color:Colors.red,fontSize:12))),
  SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(10,8,10,12),child:Row(children:[
   IconButton.filledTonal(tooltip:_listening?'Stop listening':'Speak question',onPressed:_busy?null:_toggleMic,icon:Icon(_listening?Icons.mic:Icons.mic_none,color:_listening?Colors.red:null)),
   const SizedBox(width:6),Expanded(child:TextField(controller:_input,minLines:1,maxLines:4,textInputAction:TextInputAction.send,onSubmitted:(_)=>_send(),decoration:InputDecoration(hintText:_listening?'Bol kar sawal poochein...':'Apna sawal likhein...',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide.none)))),
   const SizedBox(width:6),IconButton.filled(onPressed:_busy?null:()=>_send(),icon:const Icon(Icons.send)),
  ]))),
 ]));
}

Future<Map<String,Object?>?> customerForOrder(Map<String,Object?> order) async { final id=order['customer_id']; if(id==null)return null; final rows=await AppDb.instance.db.query('customers',where:'id=?',whereArgs:[id]); return rows.isEmpty?null:rows.first; }
String? whatsappPhone(String? raw) {
 if(raw==null||raw.trim().isEmpty)return null;
 var n=raw.replaceAll(RegExp(r'[^0-9]'),'');
 if(n.startsWith('00'))n=n.substring(2);
 if(n.startsWith('0'))n='92'+n.substring(1);
 else if(n.length==10&&n.startsWith('3'))n='92'+n;
 if(n.length<10)return null;
 return '+$n';
}
Future<void> shareReceiptFile(File file,String message,{String? customerPhone}) async {
 final phone=whatsappPhone(customerPhone);
 if(phone!=null){
  try{
   final opened=await SocialSenderWhatsapp.instance.send(phone:phone,text:message,files:[file.path]);
   if(opened)return;
  }catch(_){}
 }
 await Share.shareXFiles([XFile(file.path)],text:message);
}
Future<void> shareOrderReceipt(Map<String,Object?> order) async {
 final customer=await customerForOrder(order);
 final settings=await readSettings();
 final file=await createReceiptImage(order,customer,settings);
 await shareReceiptFile(file,'Receipt '+order['number'].toString(),customerPhone:customer?['phone']?.toString());
}
Future<String?> customerPhoneForPayment(Map<String,Object?> payment) async {
 final id=payment['customer_id'];
 if(id==null)return null;
 final rows=await AppDb.instance.db.query('customers',columns:['phone'],where:'id=?',whereArgs:[id]);
 return rows.isEmpty?null:rows.first['phone']?.toString();
}
Future<void> sharePaymentReceipt(Map<String,Object?> payment) async {
 final file=await createPaymentReceiptImage(payment,await readSettings());
 final phone=await customerPhoneForPayment(payment);
 await shareReceiptFile(file,'Payment receipt PAY-${payment['id']}',customerPhone:phone);
}
String slipSetting(Map<String,String> settings,String type,String key,String fallback)=>settings['slip_${type}_${key}']??fallback;
TextAlign slipTextAlign(String value)=>value=='Left'?TextAlign.left:value=='Right'?TextAlign.right:TextAlign.center;
double slipNum(Map<String,String> settings,String type,String key,double fallback)=>double.tryParse(slipSetting(settings,type,key,fallback.toString()))??fallback;
Future<File> createReceiptImage(Map<String,Object?> order, Map<String,Object?>? customer, Map<String,String> settings) async {
  const width = 576.0;
  final left=slipNum(settings,'order','left',28), right=slipNum(settings,'order','right',28);
  final top=slipNum(settings,'order','top',22), bottom=slipNum(settings,'order','bottom',12);
  final fontSize=slipNum(settings,'order','font_size',22), lineSpace=slipNum(settings,'order','line_space',5);
  final fontFamily=slipSetting(settings,'order','font_family','monospace');
  final align=slipTextAlign(slipSetting(settings,'order','align','Center'));
  final maxTextWidth=math.max(100.0,width-left-right);
  final shop = (settings['shop']?.trim().isNotEmpty == true) ? settings['shop']!.trim() : 'TAILOR MASTER PRO';
  final lines = <String>[
    shop.toUpperCase(),
    if ((settings['address'] ?? '').trim().isNotEmpty) settings['address']!.trim(),
    if ((settings['phone'] ?? '').trim().isNotEmpty) 'Phone: ' + settings['phone']!.trim(),
    '================================================',
    slipSetting(settings,'order','heading','                 RECEIPT / ORDER SLIP'),
    '------------------------------------------------',
    'ORDER ID: ${order['number']}',
    'DATE & TIME: ' + dateTimeText(order['created']),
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
    slipSetting(settings,'order','thanks','          THANK YOU FOR YOUR BUSINESS!'),
    slipSetting(settings,'order','footer','              Please visit again.'),
  ];
  final painters = <TextPainter>[];
  for (var i = 0; i < lines.length; i++) {
    final strong=(i==0||i==4||i>=lines.length-2);
    final style=TextStyle(fontSize:fontSize*(strong?1.14:1),color:Colors.black,fontWeight:strong?FontWeight.bold:FontWeight.normal,fontFamily:fontFamily);
    final painter=TextPainter(text:TextSpan(text:lines[i],style:style),textDirection:ui.TextDirection.ltr,textAlign:align)..layout(maxWidth:maxTextWidth);
    painters.add(painter);
  }
  final logoPath = (settings['logo_path'] ?? '').trim();
  ui.Image? logoImage;
  if (logoPath.isNotEmpty && await File(logoPath).exists()) {
    try {
      final codec = await ui.instantiateImageCodec(await File(logoPath).readAsBytes(), targetWidth: 220);
      final frame = await codec.getNextFrame();
      logoImage = frame.image;
      codec.dispose();
    } catch (_) {}
  }
  final logoBoxHeight=slipNum(settings,'order','logo_height',84);
  final logoWidth=slipNum(settings,'order','logo_width',190);
  final logoGap=slipNum(settings,'order','logo_gap',20);
  final logoAlign=slipSetting(settings,'order','logo_align','Center');
  final recorder=ui.PictureRecorder();
  final canvas=Canvas(recorder);
  canvas.drawColor(Colors.white,BlendMode.src);
  var y=top;
  if (logoImage != null) {
    final iw = logoImage.width.toDouble(), ih = logoImage.height.toDouble();
    final scale=math.min(logoWidth/iw,logoBoxHeight/ih);
    final dw=iw*scale,dh=ih*scale;
    final x=logoAlign=='Left'?left:logoAlign=='Right'?width-right-dw:(width-dw)/2;
    canvas.drawImageRect(logoImage,Rect.fromLTWH(0,0,iw,ih),Rect.fromLTWH(x,y,dw,dh),Paint()..filterQuality=FilterQuality.high);
    y+=logoBoxHeight+logoGap;
    logoImage.dispose();
  }
  for(final painter in painters){painter.paint(canvas,Offset(left,y));y+=painter.height+lineSpace;}
  final picture=recorder.endRecording();
  final image=await picture.toImage(width.toInt(),(y+bottom).ceil());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final dir = await getApplicationDocumentsDirectory();
  final safe = (order['number'] ?? 'receipt').toString().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final file = File(p.join(dir.path, 'Receipt_' + safe + '.png'));
  await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
  return file;
}


Future<File> createPaymentReceiptImage(Map<String,Object?> payment,Map<String,String> settings) async {
 const width=576.0;
 final left=slipNum(settings,'payment','left',28),right=slipNum(settings,'payment','right',28);
 final top=slipNum(settings,'payment','top',18),bottom=slipNum(settings,'payment','bottom',12);
 final fontSize=slipNum(settings,'payment','font_size',22),lineSpace=slipNum(settings,'payment','line_space',5);
 final fontFamily=slipSetting(settings,'payment','font_family','monospace');
 final align=slipTextAlign(slipSetting(settings,'payment','align','Center'));
 final maxTextWidth=math.max(100.0,width-left-right);
 final lines=<String>[
 (settings['shop']?.trim().isNotEmpty==true?settings['shop']!.trim():'TAILOR MASTER PRO').toUpperCase(),
 if((settings['address']??'').trim().isNotEmpty)settings['address']!.trim(),
 if((settings['phone']??'').trim().isNotEmpty)'Phone: '+settings['phone']!.trim(),
 '================================================',slipSetting(settings,'payment','heading','                 PAYMENT RECEIPT'),'------------------------------------------------',
 'RECEIPT NO: PAY-${payment['id']}','DATE & TIME: '+dateTimeText(payment['created']),
 'RECEIVED FROM: ${payment['payer_name']??'—'}','SOURCE: ${payment['source']??'—'}',
 'CUSTOMER ID: ${payment['customer_id']??'Non-customer'}','ORDER ID: ${payment['order_id']??'—'}',
 'PURPOSE: ${payment['kind']??'—'}','METHOD: ${payment['method']??'—'}','------------------------------------------------',
 'AMOUNT RECEIVED: '+money(payment['amount'] as num),
 if((payment['details']??'').toString().trim().isNotEmpty)'DETAILS: ${payment['details']}',
 '------------------------------------------------',slipSetting(settings,'payment','thanks','          THANK YOU FOR YOUR PAYMENT!')
 ];
 final painters=<TextPainter>[];
 for(var i=0;i<lines.length;i++){final strong=i==0||i==4||i==lines.length-1;final st=TextStyle(fontSize:fontSize*(strong?1.14:1),color:Colors.black,fontWeight:strong?FontWeight.bold:FontWeight.normal,fontFamily:fontFamily);final tp=TextPainter(text:TextSpan(text:lines[i],style:st),textDirection:ui.TextDirection.ltr,textAlign:align)..layout(maxWidth:maxTextWidth);painters.add(tp);}
 final rec=ui.PictureRecorder();final canvas=Canvas(rec);canvas.drawColor(Colors.white,BlendMode.src);var y=top;
 final logoWidth=slipNum(settings,'payment','logo_width',150),logoHeight=slipNum(settings,'payment','logo_height',90),logoGap=slipNum(settings,'payment','logo_gap',10),logoAlign=slipSetting(settings,'payment','logo_align','Center');
 final lp=settings['logo_path']??'';
 if(lp.isNotEmpty&&File(lp).existsSync()){try{final codec=await ui.instantiateImageCodec(await File(lp).readAsBytes(),targetWidth:logoWidth.ceil());final frame=await codec.getNextFrame();final im=frame.image;final scale=math.min(logoWidth/im.width,logoHeight/im.height),dw=im.width*scale,dh=im.height*scale;final x=logoAlign=='Left'?left:logoAlign=='Right'?width-right-dw:(width-dw)/2;canvas.drawImageRect(im,Rect.fromLTWH(0,0,im.width.toDouble(),im.height.toDouble()),Rect.fromLTWH(x,y,dw,dh),Paint()..filterQuality=FilterQuality.high);y+=logoHeight+logoGap;im.dispose();codec.dispose();}catch(_){}}
 for(final tp in painters){tp.paint(canvas,Offset(left,y));y+=tp.height+lineSpace;}
 final pic=rec.endRecording();final img=await pic.toImage(width.toInt(),(y+bottom).ceil());final bytes=await img.toByteData(format:ui.ImageByteFormat.png);img.dispose();
 final dir=await getApplicationDocumentsDirectory();final file=File(p.join(dir.path,'Payment_Receipt_${payment['id']}.png'));await file.writeAsBytes(bytes!.buffer.asUint8List(),flush:true);return file;
}

class TailorApp extends StatelessWidget {
  const TailorApp({super.key});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<ThemeMode>(
    valueListenable: appThemeMode,
    builder: (context, mode, _) => ValueListenableBuilder<Color>(
      valueListenable: appAccentColor,
      builder: (context, accent, __) => MaterialApp(
        title: 'Tailor Master Pro', debugShowCheckedModeBanner: false, themeMode: mode,
        themeAnimationDuration: const Duration(milliseconds: 420),
        themeAnimationCurve: Curves.easeInOutCubic,
        theme: ThemeData(useMaterial3: true, brightness: Brightness.light,
          colorScheme: ColorScheme.fromSeed(seedColor: accent, primary: accent, secondary: gold),
          scaffoldBackgroundColor: const Color(0xFFF3F5FA),
          appBarTheme: AppBarTheme(backgroundColor: accent, foregroundColor: Colors.white, elevation: 3, shadowColor: accent.withOpacity(.22)),
          cardTheme: CardThemeData(color: Colors.white, elevation: 5, shadowColor: accent.withOpacity(.16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
          elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(elevation: 3, shadowColor: accent.withOpacity(.3), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
          filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
          inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: accent.withOpacity(.12))), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: accent, width: 1.6))),
          navigationBarTheme: NavigationBarThemeData(elevation: 8, indicatorColor: accent.withOpacity(.15), backgroundColor: Colors.white),
        ),
        darkTheme: ThemeData(useMaterial3:true, brightness:Brightness.dark, colorScheme:ColorScheme.fromSeed(seedColor:accent,primary:accent,secondary:gold,brightness:Brightness.dark),scaffoldBackgroundColor:const Color(0xFF111827),cardTheme:CardThemeData(elevation:5,shadowColor:accent.withOpacity(.24),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20))),appBarTheme:AppBarTheme(backgroundColor:accent,foregroundColor:Colors.white,elevation:3),elevatedButtonTheme:ElevatedButtonThemeData(style:ElevatedButton.styleFrom(elevation:3,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)))),filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(elevation:2,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)))),navigationBarTheme:NavigationBarThemeData(elevation:8,indicatorColor:accent.withOpacity(.2))),

        home: Directionality(textDirection:(appLanguage=='Urdu'||appLanguage=='Arabic')?ui.TextDirection.rtl:ui.TextDirection.ltr,child:const MainTabs()),
      ),
    ),
  );
}

class MainTabs extends StatefulWidget {
  const MainTabs({super.key});
  @override State<MainTabs> createState()=>_MainTabsState();
}
class _MainTabsState extends State<MainTabs>{
  int index=0;
  final pages=const [Dashboard(),OrdersPage(),MeasurementsPage(),CustomersPage(),StockPage(),MorePage()];
  @override
  Widget build(BuildContext c)=>Scaffold(
    body:SafeArea(child:AnimatedSwitcher(
      duration:const Duration(milliseconds:320),switchInCurve:Curves.easeOutCubic,switchOutCurve:Curves.easeInCubic,
      transitionBuilder:(child,animation)=>FadeTransition(opacity:animation,child:ScaleTransition(scale:Tween<double>(begin:.975,end:1).animate(animation),child:child)),
      child:KeyedSubtree(key:ValueKey(index),child:pages[index]),
    )),
    bottomNavigationBar:NavigationBar(
      labelBehavior:NavigationDestinationLabelBehavior.alwaysHide,
      selectedIndex:index,
      onDestinationSelected:(v)=>setState(()=>index=v),
      destinations:const [
        NavigationDestination(icon:Icon(Icons.dashboard),label:'Home'),
        NavigationDestination(icon:Icon(Icons.receipt_long),label:'Orders'),
        NavigationDestination(icon:Icon(Icons.straighten),label:'Measurements'),
        NavigationDestination(icon:Icon(Icons.people),label:'Customers'),
        NavigationDestination(icon:Icon(Icons.inventory_2),label:'Stock'),
        NavigationDestination(icon:Icon(Icons.grid_view),label:'More'),
      ],
    ),
  );
}


class ClockPanel extends StatefulWidget { const ClockPanel({super.key}); @override State<ClockPanel> createState()=>_ClockPanelState(); }
class _ClockPanelState extends State<ClockPanel>{
 String theme='Classic',shopName='Tailor Master Pro';
 double themeIndex=0;
 final themes=clockThemeColors;
 List<String> get themeNames=>themes.keys.toList();
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
  final rows=await AppDb.instance.db.query('settings',where:'key IN (?,?)',whereArgs:['clock_theme','shop']);
  final values={for(final r in rows)r['key'].toString():r['value']?.toString()??''};
  if(!mounted)return;
  final selected=themes.containsKey(values['clock_theme'])?values['clock_theme']!:'Classic';
  setState((){
   theme=selected;
   themeIndex=themeNames.indexOf(selected).toDouble();
   shopName=values['shop']?.trim().isNotEmpty==true?values['shop']!.trim():'Tailor Master Pro';
  });
  appAccentColor.value=themes[theme]??navy;
 }
 void _previewTheme(double v){
  final index=v.round().clamp(0,themeNames.length-1);
  final selected=themeNames[index];
  setState(() { themeIndex=v; theme=selected; });
  appAccentColor.value=themes[selected]??navy;
 }
 Future<void> _saveTheme(double v)async{
  final selected=themeNames[v.round().clamp(0,themeNames.length-1)];
  await AppDb.instance.db.insert('settings',{'key':'clock_theme','value':selected},conflictAlgorithm:ConflictAlgorithm.replace);
 }
 @override Widget build(BuildContext c)=>StreamBuilder<DateTime>(stream:Stream<DateTime>.periodic(const Duration(seconds:1),(_)=>DateTime.now()),initialData:DateTime.now(),builder:(c,s){
 final now=s.data??DateTime.now();final col=themes[theme]??navy;
 return AnimatedContainer(duration:const Duration(milliseconds:420),curve:Curves.easeInOutCubic,padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color.lerp(col,Colors.white,.08)!,col,col.withOpacity(.82)]),borderRadius:BorderRadius.circular(25),border:Border.all(color:Colors.white.withOpacity(.24)),boxShadow:[BoxShadow(color:col.withOpacity(.3),blurRadius:22,offset:const Offset(0,9)),const BoxShadow(color:Color(0x18000000),blurRadius:5,offset:Offset(0,2))]),child:Column(children:[
 Row(children:[const Icon(Icons.access_time_rounded,color:Colors.white70),const SizedBox(width:8),Expanded(child:Text(shopName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.w800,letterSpacing:.3))),Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:Colors.white.withOpacity(.16),borderRadius:BorderRadius.circular(20),border:Border.all(color:Colors.white24)),child:Text(theme,style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w700)))]),
 const SizedBox(height:15),Row(children:[
 Expanded(child:Column(children:[const Text('LIVE TIME',style:TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:1.4)),const SizedBox(height:6),Text(DateFormat('hh:mm:ss').format(now),style:const TextStyle(color:Colors.white,fontSize:27,fontWeight:FontWeight.w800,fontFeatures:[ui.FontFeature.tabularFigures()])),Text(DateFormat('EEEE, dd MMM yyyy').format(now),style:const TextStyle(color:Colors.white70,fontSize:11))])),
 Container(width:1,height:104,color:Colors.white30),const SizedBox(width:14),
 Expanded(child:Column(children:[const Text('ANALOG',style:TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:1.4)),const SizedBox(height:6),SizedBox(width:104,height:104,child:CustomPaint(painter:AnalogClockPainter(now,col)))]))
 ]),
 const SizedBox(height:10),
 Row(children:[const Icon(Icons.palette_outlined,color:Colors.white70,size:17),const SizedBox(width:7),const Text('Swipe to change theme',style:TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w600)),const Spacer(),Text('${themeNames.indexOf(theme)+1} / ${themeNames.length}',style:const TextStyle(color:Colors.white70,fontSize:10))]),
 SliderTheme(data:SliderTheme.of(c).copyWith(activeTrackColor:Colors.white,inactiveTrackColor:Colors.white30,thumbColor:Colors.white,overlayColor:Colors.white24,trackHeight:4,thumbShape:const RoundSliderThumbShape(enabledThumbRadius:8)),child:Slider(min:0,max:(themeNames.length-1).toDouble(),divisions:themeNames.length-1,value:themeIndex,onChanged:_previewTheme,onChangeEnd:_saveTheme)),
 Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:themeNames.map((name)=>Container(width:17,height:17,decoration:BoxDecoration(color:themes[name],shape:BoxShape.circle,border:Border.all(color:Colors.white.withOpacity(theme==name?1:.45),width:theme==name?2:1),boxShadow:theme==name?[const BoxShadow(color:Colors.black26,blurRadius:5,offset:Offset(0,2))]:[]))).toList())
 ]));});
}
class AnalogClockPainter extends CustomPainter{
 final DateTime time;final Color color;AnalogClockPainter(this.time,this.color);
 @override void paint(Canvas canvas,Size size){
  final c=Offset(size.width/2,size.height/2);
  final r=math.min(size.width,size.height)*.49;
  canvas.drawCircle(c,r,Paint()..color=color.withOpacity(.35)..maskFilter=const MaskFilter.blur(BlurStyle.normal,3));
  canvas.drawCircle(c,r*.965,Paint()..color=color);
  canvas.drawCircle(c,r*.875,Paint()..color=const Color(0xFFFFFFFF));
  canvas.drawCircle(c,r*.875,Paint()..color=const Color(0xFFE5E7EB)..style=PaintingStyle.stroke..strokeWidth=1);
  for(int i=0;i<60;i++){
   final a=i*math.pi/30-math.pi/2;final major=i%5==0;
   final p1=Offset(c.dx+(r*.83-(major?7:4))*math.cos(a),c.dy+(r*.83-(major?7:4))*math.sin(a));
   final p2=Offset(c.dx+(r*.83-1)*math.cos(a),c.dy+(r*.83-1)*math.sin(a));
   canvas.drawLine(p1,p2,Paint()..color=const Color(0xFF222222)..strokeWidth=major?1.7:0.8..strokeCap=StrokeCap.round);
  }
  for(int n=1;n<=12;n++){
   final a=n*math.pi/6-math.pi/2,rad=r*.65;final isCardinal=n==12||n==3||n==6||n==9;
   final tp=TextPainter(text:TextSpan(text:'$n',style:TextStyle(color:isCardinal?color:const Color(0xFF171717),fontSize:r*.19,fontWeight:FontWeight.w600,fontFamily:'serif')),textDirection:ui.TextDirection.ltr)..layout();
   tp.paint(canvas,Offset(c.dx+rad*math.cos(a)-tp.width/2,c.dy+rad*math.sin(a)-tp.height/2));
  }
  final sec=time.second/60,min=(time.minute+sec)/60,hour=((time.hour%12)+min)/12;
  void hand(double f,double len,double w,Color col){final a=f*2*math.pi-math.pi/2;final tip=Offset(c.dx+len*math.cos(a),c.dy+len*math.sin(a));final tail=Offset(c.dx-len*.16*math.cos(a),c.dy-len*.16*math.sin(a));canvas.drawLine(tail,tip,Paint()..color=col..strokeWidth=w..strokeCap=StrokeCap.round);}
  hand(hour,r*.39,math.max(2.0,r*.045),const Color(0xFF111111));hand(min,r*.59,math.max(1.5,r*.027),const Color(0xFF111111));hand(sec,r*.69,math.max(.8,r*.009),const Color(0xFF333333));
  canvas.drawCircle(c,r*.045,Paint()..color=const Color(0xFF171717));canvas.drawCircle(c,r*.018,Paint()..color=color);
 }
 @override bool shouldRepaint(covariant AnalogClockPainter old)=>old.time.second!=time.second||old.color!=color;
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override State<Dashboard> createState()=>_DashboardState();
}
class _DashboardState extends State<Dashboard>{
  int orders=0,pending=0,customers=0,lowStock=0;
  double paid=0,expenses=0,balance=0;
  String shopLogo='',shopName='Tailor Master Pro';
  bool loading=true;
  Future<void> load()async{
    final db=AppDb.instance;
    final os=await db.rows('orders'),cs=await db.rows('customers'),ss=await db.rows('stock');
    final p=await db.sum('payments'),e=await db.sum('expenses');
    final sr=await db.rows('settings');
    final settings={for(final r in sr)r['key'].toString():r['value']?.toString()??''};
    if(!mounted)return;
    setState((){
      orders=os.length;
      pending=os.where((r)=>!['Delivered','Cancelled','Completed'].contains(r['status'])).length;
      customers=cs.length;
      lowStock=ss.where((r)=>(r['qty'] as num)<=((r['min_qty'] as num?)??0)).length;
      paid=p;expenses=e;shopLogo=settings['logo_path']??'';
      shopName=(settings['shop']??'Tailor Master Pro').trim();
      balance=os.fold<double>(0,(a,r)=>a+((r['balance'] as num?)?.toDouble()??0));
      loading=false;
    });
  }
  @override void initState(){super.initState();load();}
  Widget metric(String title,String value,IconData icon,Color tint,VoidCallback tap){
    return InkWell(onTap:tap,borderRadius:BorderRadius.circular(19),child:Container(
      padding:const EdgeInsets.all(14),
      decoration:BoxDecoration(color:Theme.of(context).cardColor,borderRadius:BorderRadius.circular(19),
        border:Border.all(color:tint.withOpacity(.13)),
        boxShadow:[BoxShadow(color:tint.withOpacity(.07),blurRadius:15,offset:const Offset(0,6))]),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Container(width:36,height:36,decoration:BoxDecoration(color:tint.withOpacity(.12),borderRadius:BorderRadius.circular(12)),child:Icon(icon,color:tint,size:19)),const Spacer(),Icon(Icons.arrow_outward_rounded,color:tint.withOpacity(.6),size:15)]),
        const SizedBox(height:12),Text(value,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
        const SizedBox(height:3),Text(title,style:TextStyle(fontSize:12,color:Theme.of(context).textTheme.bodySmall?.color,fontWeight:FontWeight.w600))
      ])));
  }
  @override Widget build(BuildContext c)=>RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.fromLTRB(14,12,14,24),children:[
    Row(children:[
      Container(width:48,height:48,decoration:BoxDecoration(color:navy,borderRadius:BorderRadius.circular(15),boxShadow:[BoxShadow(color:navy.withOpacity(.2),blurRadius:12,offset:const Offset(0,5))]),clipBehavior:Clip.antiAlias,
        child:shopLogo.isNotEmpty&&File(shopLogo).existsSync()?Image.file(File(shopLogo),fit:BoxFit.contain):const Center(child:Text('TM',style:TextStyle(color:gold,fontSize:20,fontWeight:FontWeight.w900)))),
      const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Welcome back',style:TextStyle(fontSize:11,color:Theme.of(c).textTheme.bodySmall?.color)),
        Text(shopName,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900),maxLines:1,overflow:TextOverflow.ellipsis)
      ])),
      IconButton.filledTonal(tooltip:'Tailor AI',onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AiAssistantPage())),icon:const Icon(Icons.auto_awesome_rounded)),
      IconButton.filledTonal(tooltip:'Search',onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const SearchPage())),icon:const Icon(Icons.search_rounded))
    ]),
    const SizedBox(height:14),const ClockPanel(),const SizedBox(height:18),
    Container(padding:const EdgeInsets.all(17),decoration:BoxDecoration(gradient:LinearGradient(colors:[appAccentColor.value,Color.lerp(appAccentColor.value,Colors.black,.28)!],begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(23),boxShadow:[BoxShadow(color:appAccentColor.value.withOpacity(.22),blurRadius:18,offset:const Offset(0,8))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text("Let’s keep your shop moving",style:TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.w800)),
      const SizedBox(height:5),const Text('Create a booking or manage your customers.',style:TextStyle(color:Colors.white70,fontSize:12)),
      const SizedBox(height:14),Row(children:[
        Expanded(child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:appAccentColor.value),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrderForm())).then((_)=>load()),icon:const Icon(Icons.add),label:const Text('New order'))),
        const SizedBox(width:9),
        Expanded(child:OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:const BorderSide(color:Colors.white70)),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const CustomerForm())).then((_)=>load()),icon:const Icon(Icons.person_add_alt_1),label:const Text('Add customer')))
      ])
    ])),
    const SizedBox(height:19),Row(children:[const Expanded(child:Text('Shop overview',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800))),TextButton(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const ReportsPage())),child:const Text('View reports'))]),
    const SizedBox(height:8),
    if(loading)const Center(child:Padding(padding:EdgeInsets.all(28),child:CircularProgressIndicator()))
    else GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:1.48,crossAxisSpacing:10,mainAxisSpacing:10,children:[
      metric('Total orders',orders.toString(),Icons.receipt_long_rounded,violet,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrdersPage()))),
      metric('Pending orders',pending.toString(),Icons.pending_actions_rounded,Colors.orange,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrdersPage(pendingOnly:true)))),
      metric('Customers',customers.toString(),Icons.people_alt_rounded,Colors.teal,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const CustomersPage()))),
      metric('Low stock items',lowStock.toString(),Icons.inventory_2_rounded,Colors.red,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const StockPage()))),
      metric('Payments received',money(paid),Icons.payments_rounded,Colors.green,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AccountsPage()))),
      metric('Outstanding',money(balance),Icons.account_balance_wallet_rounded,Colors.deepOrange,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const OrdersPage()))),
      metric('Expenses',money(expenses),Icons.money_off_rounded,Colors.blueGrey,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AccountsPage()))),
      metric('Net cash movement',money(paid-expenses),Icons.trending_up_rounded,navy,()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const AccountsPage())))
    ]),
    const SizedBox(height:18),const Text('Quick access',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800)),const SizedBox(height:8),
    Wrap(spacing:8,runSpacing:8,children:[
      ActionChip(avatar:const Icon(Icons.straighten,size:17),label:const Text('Measurements'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const MeasurementsPage()))),
      ActionChip(avatar:const Icon(Icons.inventory_2_outlined,size:17),label:const Text('Stock'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const StockPage()))),
      ActionChip(avatar:const Icon(Icons.bar_chart_rounded,size:17),label:const Text('Reports'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const ReportsPage()))),
      ActionChip(avatar:const Icon(Icons.backup_outlined,size:17),label:const Text('Backup'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const BackupPage())))
    ])
  ]));
}

class SearchPage extends StatefulWidget { const SearchPage({super.key}); @override State<SearchPage> createState()=>_SearchPageState(); }
class _SearchPageState extends State<SearchPage>{
 final ctl=TextEditingController(); String type='All'; DateTime? day; List<Map<String,Object?>> results=[]; bool loading=true;
 final labels={'customers':'Customer','orders':'Order / Booking','payments':'Payment','measurements':'Measurement','stock':'Stock','expenses':'Expense','audit_logs':'Activity'};
 @override void initState(){super.initState();_run();} @override void dispose(){ctl.dispose();super.dispose();}
 Future<void> _run() async {setState(()=>loading=true);final db=AppDb.instance.db;final tables=type=='All'?labels.keys.toList():[labels.entries.firstWhere((e)=>e.value==type).key];final out=<Map<String,Object?>>[];
 for(final t in tables){for(final r in await db.query(t,orderBy:'id DESC')){final q=ctl.text.trim().toLowerCase();final hay=r.values.map((v)=>v?.toString()??'').join(' ').toLowerCase();if(q.isNotEmpty&&!hay.contains(q))continue;final d=DateTime.tryParse((r['created']??'').toString());if(day!=null&&(d==null||d.year!=day!.year||d.month!=day!.month||d.day!=day!.day))continue;out.add({...r,'_table':t,'_label':labels[t]??t});}}
 out.sort((a,b)=>(b['created']??'').toString().compareTo((a['created']??'').toString()));if(mounted)setState((){results=out;loading=false;});}
 String _title(Map<String,Object?> r){final t=r['_table'];if(t=='customers')return (r['name']??'Customer').toString();if(t=='orders')return (r['number']??'Order').toString()+' · '+(r['item']??'').toString();if(t=='payments')return 'Payment · '+money((r['amount'] as num?)??0);if(t=='measurements')return (r['garment']??'Measurement').toString();if(t=='stock')return (r['name']??'Stock').toString();return (r['title']??'Expense').toString();}
 Future<void> _pick()async{final d=await showDatePicker(context:context,initialDate:day??DateTime.now(),firstDate:DateTime(2018),lastDate:DateTime(2100));if(d!=null){setState(()=>day=d);_run();}}
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Search records'),actions:[PopupMenuButton<String>(icon:const Icon(Icons.filter_list),onSelected:(v){setState(()=>type=v);_run();},itemBuilder:(_)=>['All',...labels.values].map((v)=>PopupMenuItem(value:v,child:Text(v))).toList()),IconButton(icon:const Icon(Icons.calendar_month),onPressed:_pick)]),
 body:Column(children:[Padding(padding:const EdgeInsets.all(12),child:TextField(controller:ctl,autofocus:true,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Search name, phone, bill, payment…',suffixIcon:IconButton(icon:const Icon(Icons.close),onPressed:(){ctl.clear();_run();}),border:OutlineInputBorder(borderRadius:BorderRadius.circular(14))),onChanged:(_)=>_run())),
 Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[Chip(label:Text(type)),if(day!=null)ActionChip(label:Text(DateFormat('dd MMM yyyy').format(day!)),onPressed:(){setState(()=>day=null);_run();}),const Spacer(),TextButton.icon(onPressed:(){setState((){type='All';day=null;ctl.clear();});_run();},icon:const Icon(Icons.refresh),label:const Text('Clear'))])),
 Expanded(child:loading?const Center(child:CircularProgressIndicator()):results.isEmpty?empty('No matching records.'):ListView.builder(itemCount:results.length,itemBuilder:(c,i){final r=results[i];return Card(child:ListTile(leading:const Icon(Icons.manage_search),title:Text(_title(r)),subtitle:Text((r['_label']??'').toString()+' · '+dateTimeText(r['created'])),trailing:Text('#'+r['id'].toString())));})),
 ]));}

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
            await AppDb.instance.db.update('orders', {'status':v,'updated':DateTime.now().toIso8601String()}, where:'id=?', whereArgs:[r['id']]);await logAction('Status changed','Order',r['id'] as int,'New status: '+v);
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
  final item=TextEditingController();
  final qty=TextEditingController(text:'1');
  final charge=TextEditingController();
  final advance=TextEditingController(text:'0');
  final discount=TextEditingController(text:'0');
  final discountNote=TextEditingController();
  final notes=TextEditingController();
  String category='Shalwar Kameez';
  String status='New';
  int? customerId;
  List<Map<String,Object?>> customers=[];
  List<Map<String,Object?>> garmentTypes=[];
  List<String> orderStatuses=['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready'];
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    customers=await AppDb.instance.rows('customers');
    garmentTypes=await AppDb.instance.db.query('garment_types',orderBy:'name COLLATE NOCASE');
    final statusRows=await AppDb.instance.db.query('order_statuses',orderBy:'position ASC,id ASC');
    if(statusRows.isNotEmpty)orderStatuses=statusRows.map((x)=>x['name'].toString()).toList();
    if(garmentTypes.isEmpty){
      for(final name in ['Shalwar Kameez','Kurta','Pajama','Coat','Waistcoat','Shalwar','Kameez','Trouser','Sherwani','Blouse','Dress','Uniform','Alteration']){
        await AppDb.instance.add('garment_types',{'name':name});
      }
      garmentTypes=await AppDb.instance.db.query('garment_types',orderBy:'name COLLATE NOCASE');
    }
    if(garmentTypes.isNotEmpty&&!garmentTypes.any((x)=>x['name']==category))category=garmentTypes.first['name'].toString();
    item.text=category;
    if(mounted)setState((){});
  }
  DateTime due=DateTime.now().add(const Duration(days:7));
  double get subtotal=>(double.tryParse(charge.text)??0)*(int.tryParse(qty.text)??1);
  double get discountValue=>double.tryParse(discount.text)??0;
  double get total=>(subtotal-discountValue).clamp(0,double.infinity).toDouble();
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(top:9),child:TextField(controller:c,keyboardType:const {'Quantity','Stitching charge per item','Advance received'}.contains(label)?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext c)=>Scaffold(
    appBar:AppBar(title:const Text('New order')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      if(customers.isNotEmpty)DropdownButtonFormField<int>(value:customerId,decoration:const InputDecoration(labelText:'Select customer (Customer ID)'),items:customers.map((r)=>DropdownMenuItem<int>(value:r['id'] as int,child:Text("${r['customer_code']??'CUS-${r['id']}'} · ${r['name']}"))).toList(),onChanged:(v)=>setState(()=>customerId=v)),
      if(customers.isEmpty)const Padding(padding:EdgeInsets.only(bottom:8),child:Text('No customers saved yet. Add a customer first to link this order.')),
      DropdownButtonFormField<String>(
        value:garmentTypes.any((x)=>x['name']==category)?category:null,
        decoration:const InputDecoration(labelText:'Select garment / item'),
        items:garmentTypes.map((x)=>DropdownMenuItem<String>(value:x['name'].toString(),child:Text(x['name'].toString()))).toList(),
        onChanged:(v){if(v!=null)setState((){category=v;item.text=v;});},
      ),
      field('Quantity',qty),field('Stitching charge per item',charge),field('Discount amount',discount),field('Discount reason (optional)',discountNote),field('Advance received',advance),
      DropdownButtonFormField<String>(initialValue:orderStatuses.contains(status)?status:(orderStatuses.isNotEmpty?orderStatuses.first:'New'),items:orderStatuses.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>status=v??'New')),
      ListTile(title:const Text('Delivery date'),subtitle:Text(DateFormat('dd MMM yyyy').format(due)),trailing:const Icon(Icons.calendar_month),onTap:()async{
        final selected=await showDatePicker(context:c,initialDate:due,firstDate:DateTime.now().subtract(const Duration(days:365)),lastDate:DateTime.now().add(const Duration(days:3650)));
        if(selected!=null)setState(()=>due=selected);
      }),
      field('Special instructions',notes),
      Text('Subtotal '+money(subtotal)+' | Discount '+money(discountValue)+' | Total '+money(total)+' | Balance '+money(total-(double.tryParse(advance.text)??0))),
      const SizedBox(height:12),
      FilledButton(onPressed:save,child:const Text('Save order')),
    ]),
  );
  Future<void> save()async{
    final q=int.tryParse(qty.text)??0;
    final a=double.tryParse(advance.text)??0;
    final amount=total;
    if(category.trim().isEmpty||q<1||amount<0||discountValue<0||discountValue>subtotal||a<0||a>amount){await notifyUser(context,'Select garment and check quantity, total and advance.');return;}
    final count=Sqflite.firstIntValue(await AppDb.instance.db.rawQuery('SELECT COUNT(*) FROM orders'))??0;
    final newOrderId=await AppDb.instance.add('orders',{'number':'TMP-'+DateTime.now().year.toString()+'-'+(count+1).toString().padLeft(5,'0'),'customer_id':customerId,'item':category,'category':category,'qty':q,'total':amount,'subtotal':subtotal,'discount':discountValue,'discount_note':discountNote.text.trim(),'advance':a,'balance':amount-a,'status':status,'delivery':DateFormat('yyyy-MM-dd').format(due),'notes':notes.text,'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String()});
    await logAction('Created','Order',newOrderId,'Order booking created');
     if(a>0){final pid=await AppDb.instance.add('payments',{'amount':a,'updated':DateTime.now().toIso8601String(),'method':'Cash','kind':'Order advance','created':DateTime.now().toIso8601String(),'customer_id':customerId,'order_id':newOrderId,'payer_name':'Customer order advance','source':'Order','details':'Advance for new order'});await logAction('Recorded','Payment',pid,'Order advance: '+money(a));}
    if(mounted){
      final orderId=Sqflite.firstIntValue(await AppDb.instance.db.rawQuery('SELECT MAX(id) FROM orders'))??count+1;
      final order=(await AppDb.instance.db.query('orders',where:'id=?',whereArgs:[orderId])).first;
      Map<String,Object?>? customer;
      if(customerId!=null){final found=await AppDb.instance.db.query('customers',where:'id=?',whereArgs:[customerId]);if(found.isNotEmpty)customer=found.first;}
      final settingsRows=await AppDb.instance.rows('settings');
      final settings={for(final row in settingsRows)row['key'].toString():row['value']?.toString()??''};
      final receiptFile=await createReceiptImage(order,customer,settings);
      await showDialog<void>(context:context,builder:(dc)=>AlertDialog(
        title:const Row(children:[Icon(Icons.check_circle,color:Color(0xFF18794E)),SizedBox(width:8),Expanded(child:Text('Order saved successfully'))]),
        content:Column(mainAxisSize:MainAxisSize.min,children:[Text('Order '+order['number'].toString()+' · Thermal receipt preview'),const SizedBox(height:12),ConstrainedBox(constraints:const BoxConstraints(maxHeight:360),child:InteractiveViewer(child:Image.file(receiptFile,fit:BoxFit.contain)))]),
        actions:[
          TextButton.icon(onPressed:()async{if(dc.mounted)Navigator.pop(dc);if(mounted)await notifyUser(context,'Receipt image saved successfully.');},icon:const Icon(Icons.save_alt),label:const Text('Saved')),
          FilledButton.icon(onPressed:()async{await shareReceiptFile(receiptFile,'Receipt '+order['number'].toString(),customerPhone:customer?['phone']?.toString());if(dc.mounted)Navigator.pop(dc);},icon:const Icon(Icons.share),label:const Text('Share receipt')),
          TextButton(onPressed:()=>Navigator.pop(dc),child:const Text('Done')),
        ],
      ));
      if(mounted)Navigator.pop(context);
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
  String gender='Not specified';
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Add customer')),body:ListView(padding:const EdgeInsets.all(16),children:[
    field('Full name',name),Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Mobile number'))),field('Address',address),
    TextField(controller:customerCode,keyboardType:TextInputType.text,decoration:const InputDecoration(labelText:'Customer ID (optional)',hintText:'Leave blank to generate automatically',helperText:'Enter your own unique ID or leave blank for automatic ID.')),
    DropdownButtonFormField<String>(initialValue:gender,decoration:const InputDecoration(labelText:'Gender'),items:['Not specified','Male','Female','Child'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>gender=v!)),
    field('Reference (optional)',reference),
    field('Notes',notes),
    FilledButton(onPressed:()async{
      if(name.text.trim().isEmpty){await notifyUser(c,'Name is required.');return;}
      final customCode=customerCode.text.trim();
      if(customCode.isNotEmpty){
        final duplicate=await AppDb.instance.db.query('customers',where:'customer_code=?',whereArgs:[customCode]);
        if(duplicate.isNotEmpty){await notifyUser(c,'This Customer ID is already in use.');return;}
      }
      final id=await AppDb.instance.add('customers',{'name':name.text,'phone':phone.text,'address':address.text,'gender':gender,'notes':notes.text,'reference':reference.text.trim(),'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String()});
      final finalCode=customCode.isEmpty?'CUS-'+id.toString().padLeft(5,'0'):customCode;
      await AppDb.instance.db.update('customers',{'customer_code':finalCode,'updated':DateTime.now().toIso8601String()},where:'id=?',whereArgs:[id]);
      await logAction('Created','Customer',id,'Customer ID: '+finalCode);
      if(mounted){await notifyUser(c,'Customer saved · ID: '+finalCode);if(mounted)Navigator.pop(c);}
    },child:const Text('Save customer')),
  ]));
}

Future<File> createCustomerStatementImage(Map<String,Object?> customer,List<Map<String,Object?>> orders,List<Map<String,Object?>> payments,double total,double discounts,double paid,double balance,Map<String,String> settings) async {
 const width=680.0;
 final left=slipNum(settings,'statement','left',34),right=slipNum(settings,'statement','right',34);
 final top=slipNum(settings,'statement','top',30),bottom=slipNum(settings,'statement','bottom',24);
 final fontSize=slipNum(settings,'statement','font_size',21),lineSpace=slipNum(settings,'statement','line_space',13);
 final fontFamily=slipSetting(settings,'statement','font_family','sans-serif');
 final align=slipTextAlign(slipSetting(settings,'statement','align','Left'));
 final maxTextWidth=math.max(100.0,width-left-right);
 final shop=(settings['shop']?.trim().isNotEmpty==true?settings['shop']!.trim():'TAILOR MASTER PRO').toUpperCase();
 final lines=<String>[
  shop,
  if((settings['address']??'').trim().isNotEmpty) settings['address']!.trim(),
  if((settings['phone']??'').trim().isNotEmpty) 'Phone: ${settings['phone']!.trim()}',
  slipSetting(settings,'statement','heading','CUSTOMER ACCOUNT STATEMENT'),'================================================',
  'CUSTOMER: ${customer['name']??'—'}','CUSTOMER ID: ${customer['customer_code']??'—'}',
  'PHONE: ${customer['phone']??'—'}','DATE: ${DateFormat('dd MMM yyyy · hh:mm a').format(DateTime.now())}',
  '------------------------------------------------','TOTAL BILLS:          ${money(total)}',
  'DISCOUNT:             ${money(discounts)}','PAYMENTS RECEIVED:    ${money(paid)}',
  'TOTAL REMAINING:      ${money(balance)}','================================================','ORDER-WISE DETAIL',
  ...orders.expand((o)=>[
   '${o['number']??'Order'}  -  ${o['item']??'Stitching'}',
   'Bill: ${money((o['total'] as num?)??0)}',
   'Paid: ${money(((o['total'] as num?)??0)-((o['balance'] as num?)??0))}   Due: ${money((o['balance'] as num?)??0)}',
   if(((o['discount'] as num?)??0)>0) 'Discount: ${money((o['discount'] as num?)??0)}  (${o['discount_note']??'No reason'})',
   '------------------------------------------------',
  ]),
  'PAYMENT HISTORY',
  ...payments.map((p)=>'${dateTimeText(p['created'])} | ${money((p['amount'] as num?)??0)} | ${p['method']??'Cash'} | Order ID: ${p['order_id']??'Account'}'),
  if(payments.isEmpty) 'No payments recorded.','================================================',slipSetting(settings,'statement','footer','Thank you for choosing us.'),
 ];
 final painters=<TextPainter>[];var height=top+bottom;
 for(var i=0;i<lines.length;i++){
  final strong=i==0||i==3||i==15||i==16||i==lines.length-1;
  final tp=TextPainter(text:TextSpan(text:lines[i],style:TextStyle(fontSize:fontSize*(strong?1.2:1),fontFamily:fontFamily,color:Colors.black,fontWeight:strong?FontWeight.bold:FontWeight.w500)),textDirection:ui.TextDirection.ltr,textAlign:align)..layout(maxWidth:maxTextWidth);
  painters.add(tp);height+=tp.height+lineSpace;
 }
 final logoPath=(settings['logo_path']??'').trim();ui.Image? logo;
 if(logoPath.isNotEmpty&&await File(logoPath).exists()){try{final codec=await ui.instantiateImageCodec(await File(logoPath).readAsBytes(),targetWidth:220);final frame=await codec.getNextFrame();logo=frame.image;codec.dispose();}catch(_){}}
 final logoWidth=slipNum(settings,'statement','logo_width',190),logoHeight=slipNum(settings,'statement','logo_height',84),logoGap=slipNum(settings,'statement','logo_gap',20),logoAlign=slipSetting(settings,'statement','logo_align','Center');
 if(logo!=null)height+=logoHeight+logoGap;
 final recorder=ui.PictureRecorder();final canvas=Canvas(recorder);
 canvas.drawColor(Colors.white,BlendMode.src);
 canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(12,12,width-24,height-24),const Radius.circular(18)),Paint()..color=const Color(0xFFF3F4F6));
 var y=top;
 if(logo!=null){final iw=logo.width.toDouble(),ih=logo.height.toDouble(),scale=math.min(logoWidth/iw,logoHeight/ih),dw=iw*scale,dh=ih*scale;final x=logoAlign=='Left'?left:logoAlign=='Right'?width-right-dw:(width-dw)/2;canvas.drawImageRect(logo,Rect.fromLTWH(0,0,iw,ih),Rect.fromLTWH(x,y,dw,dh),Paint()..filterQuality=FilterQuality.high);y+=logoHeight+logoGap;logo.dispose();}
 for(var i=0;i<painters.length;i++){
  final received=lines[i].startsWith('PAYMENTS RECEIVED:'),due=lines[i].startsWith('TOTAL REMAINING:');
  if(received||due){canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left-8,y-4,maxTextWidth+16,painters[i].height+8),const Radius.circular(8)),Paint()..color=received?const Color(0xFFE5F5EC):const Color(0xFFFFE9E7));final tp=TextPainter(text:TextSpan(text:lines[i],style:TextStyle(fontSize:fontSize,fontFamily:fontFamily,fontWeight:FontWeight.bold,color:received?const Color(0xFF168447):const Color(0xFFC62828))),textDirection:ui.TextDirection.ltr,textAlign:align)..layout(maxWidth:maxTextWidth);tp.paint(canvas,Offset(left,y));}
  else{painters[i].paint(canvas,Offset(left,y));}
  y+=painters[i].height+lineSpace;
 }
 final picture=recorder.endRecording();final image=await picture.toImage(width.toInt(),height.ceil());final data=await image.toByteData(format:ui.ImageByteFormat.png);image.dispose();
 final dir=await getApplicationDocumentsDirectory();final safe=(customer['customer_code']??customer['id']??'customer').toString().replaceAll(RegExp(r'[^A-Za-z0-9_-]'),'_');
 final file=File(p.join(dir.path,'Customer_Statement_$safe.png'));await file.writeAsBytes(data!.buffer.asUint8List(),flush:true);return file;
}

class CustomerProfile extends StatefulWidget {
 final Map<String,Object?> customer;
 const CustomerProfile({super.key,required this.customer});
 @override State<CustomerProfile> createState()=>_CustomerProfileState();
}
class _CustomerProfileState extends State<CustomerProfile>{
 List<Map<String,Object?>> orders=[],payments=[],measurements=[];
 double total=0,paid=0,balance=0,discounts=0;
 int get cid=>widget.customer['id'] as int;
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
  orders=await AppDb.instance.db.query('orders',where:'customer_id=?',whereArgs:[cid],orderBy:'id DESC');
  payments=await AppDb.instance.db.query('payments',where:'customer_id=?',whereArgs:[cid],orderBy:'id DESC');
  measurements=await AppDb.instance.db.query('measurements',where:'customer_id=?',whereArgs:[cid],orderBy:'id DESC');
  total=orders.fold<double>(0,(a,o)=>a+((o['total'] as num?)??0).toDouble());
  paid=payments.fold<double>(0,(a,p)=>a+((p['amount'] as num?)??0).toDouble());
  balance=orders.fold<double>(0,(a,o)=>a+((o['balance'] as num?)??0).toDouble());
  discounts=orders.fold<double>(0,(a,o)=>a+((o['discount'] as num?)??0).toDouble());
  if(mounted)setState((){});
 }
 Future<void> _share()async{
  final settings=await readSettings();
  final file=await createCustomerStatementImage(widget.customer,orders,payments,total,discounts,paid,balance,settings);
  await shareReceiptFile(file,'Customer account statement · ${widget.customer['name']}',customerPhone:widget.customer['phone']?.toString());
 }
 @override Widget build(BuildContext c)=>Scaffold(
  appBar:AppBar(title:Text(widget.customer['name'].toString(),style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),actions:[IconButton(onPressed:_share,icon:const Icon(Icons.share))]),
  body:ListView(padding:const EdgeInsets.all(14),children:[
   ListTile(title:Text('Customer ID: ${widget.customer['customer_code']??cid}'),subtitle:Text('Phone: ${widget.customer['phone']??'—'}\nAddress: ${widget.customer['address']??'—'}')),
   GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:1.65,children:[
    stat('Total bills',money(total),Icons.receipt,violet),stat('Received',money(paid),Icons.payments,Colors.green),
    stat('Discount',money(discounts),Icons.discount,Colors.blue),stat('Remaining',money(balance),Icons.account_balance_wallet,Colors.deepOrange)]),
   FilledButton.icon(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>MoneyForm(isPayment:true,initialCustomerId:cid))).then((_)=>_load()),icon:const Icon(Icons.add_card),label:const Text('Receive payment')),
   OutlinedButton.icon(onPressed:_share,icon:const Icon(Icons.share),label:const Text('Share complete customer statement')),
   const SizedBox(height:12),const Text('Customer account sections',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
   Wrap(spacing:8,runSpacing:8,children:[
    ActionChip(avatar:const Icon(Icons.payments,color:Colors.green),label:const Text('Payments'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>CustomerRecordsPage(customer:widget.customer,section:'Payments'))).then((_)=>_load())),
    ActionChip(avatar:const Icon(Icons.straighten),label:const Text('Measurements'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>CustomerRecordsPage(customer:widget.customer,section:'Measurements'))).then((_)=>_load())),
    ActionChip(avatar:const Icon(Icons.receipt_long),label:const Text('Orders'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>CustomerRecordsPage(customer:widget.customer,section:'Orders'))).then((_)=>_load())),
    ActionChip(avatar:const Icon(Icons.history),label:const Text('Activity'),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>CustomerRecordsPage(customer:widget.customer,section:'Activity'))).then((_)=>_load())),
   ]),
   const Divider(),const Text('Orders and remaining amounts',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),
   if(orders.isEmpty)const Text('No orders yet.'),
   ...orders.map((o)=>Card(child:ExpansionTile(title:Text('${o['number']} · ${o['item']}'),subtitle:Text('Bill ${money(o['total'] as num)} · Due ${money(o['balance'] as num)}'),children:[
    ListTile(title:const Text('Subtotal'),trailing:Text(money((o['subtotal'] as num?)??(o['total'] as num)))),
    if(((o['discount'] as num?)??0)>0)ListTile(title:Text('Discount: ${o['discount_note']??''}'),trailing:Text('-${money(o['discount'] as num)}')),
    ListTile(title:const Text('Final bill'),trailing:Text(money(o['total'] as num))),
    ListTile(title:const Text('Received'),trailing:Text(money((o['total'] as num)-(o['balance'] as num)))),
    ListTile(title:const Text('Remaining'),trailing:Text(money(o['balance'] as num))),
    ListTile(title:Text('Status: ${o['status']} · Due: ${dateText(o['delivery'])}'))
   ]))),
   const Divider(),const Text('Payment history',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),
   if(payments.isEmpty)const Text('No payments recorded yet.'),
   ...payments.map((p)=>ListTile(onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>PaymentDetailsPage(payment:p))).then((_)=>_load()),leading:const Icon(Icons.payments,color:Colors.green),title:Text((p['payer_name']??widget.customer['name']).toString(),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18)),subtitle:Text('${dateTimeText(p['created'])} · ${p['method']??'Cash'} · ${p['kind']??'Payment'}'),trailing:Text('RECEIVED\n${money(p['amount'] as num)}',textAlign:TextAlign.end,style:const TextStyle(color:Colors.green,fontWeight:FontWeight.bold)))),
   const Divider(),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[const Text('Customer measurements',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),TextButton.icon(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>MeasurementEditor(customerId:cid))).then((_)=>_load()),icon:const Icon(Icons.add),label:const Text('Add new'))]),
   if(measurements.isEmpty)const Text('No saved measurements for this customer.'),
   ...measurements.map((m)=>MeasurementRecordCard(record:m,customerName:widget.customer['name'].toString(),onEdit:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>MeasurementEditor(recordId:m['id'] as int))).then((_)=>_load()))),
  ]));
}


class CustomerRecordsPage extends StatefulWidget{
 final Map<String,Object?> customer;final String section;
 const CustomerRecordsPage({super.key,required this.customer,required this.section});
 @override State<CustomerRecordsPage> createState()=>_CustomerRecordsPageState();
}
class _CustomerRecordsPageState extends State<CustomerRecordsPage>{
 List<Map<String,Object?>> rows=[];int get cid=>widget.customer['id'] as int;
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{final table=widget.section=='Payments'?'payments':widget.section=='Measurements'?'measurements':widget.section=='Orders'?'orders':'audit_logs';if(table=='audit_logs'){rows=await AppDb.instance.db.query(table,where:'entity_id=? AND entity=?',whereArgs:[cid,'Customer'],orderBy:'id DESC');}else{rows=await AppDb.instance.db.query(table,where:'customer_id=?',whereArgs:[cid],orderBy:'id DESC');}if(mounted)setState((){});}
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text('${widget.customer['name']} · ${widget.section}'),actions:widget.section=='Payments'?[IconButton(icon:const Icon(Icons.add_card),tooltip:'Receive payment',onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>MoneyForm(isPayment:true,initialCustomerId:cid))).then((_)=>_load()))]:[]),
 body:widget.section=='Payments'?ListView(children:rows.map((p)=>Card(child:ListTile(onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>PaymentDetailsPage(payment:p))),title:Text((p['payer_name']??widget.customer['name']).toString(),style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),subtitle:Text('${p['kind']??'Payment'} · ${p['method']??'Cash'} · ${dateTimeText(p['created'])}'),leading:const Icon(Icons.arrow_downward,color:Colors.green),trailing:Text('RECEIVED\n${money(p['amount'] as num)}',textAlign:TextAlign.end,style:const TextStyle(color:Colors.green,fontWeight:FontWeight.bold))))).toList())
 :widget.section=='Measurements'?ListView(children:rows.map((m)=>MeasurementRecordCard(record:m,customerName:widget.customer['name'].toString(),onEdit:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>MeasurementEditor(recordId:m['id'] as int))).then((_)=>_load()))).toList())
 :widget.section=='Orders'?ListView(children:rows.map((o)=>Card(child:ListTile(title:Text('${o['number']} · ${o['item']}'),subtitle:Text('Bill ${money(o['total'] as num)} · Balance ${money(o['balance'] as num)} · ${dateTimeText(o['created'])}'),onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>OrderDetails(order:o)))))).toList())
 :ListView(children:rows.map((r)=>ListTile(title:Text('${r['action']} · ${r['entity']}'),subtitle:Text('${r['details']??''} · ${dateTimeText(r['created'])}'))).toList()));
}

class MeasurementsPage extends StatefulWidget {
 const MeasurementsPage({super.key});
 @override State<MeasurementsPage> createState()=>_MeasurementsPageState();
}
class _MeasurementsPageState extends State<MeasurementsPage>{
 List<Map<String,Object?>> rows=[],customers=[];String search='';
 Future<void> _load()async{rows=await AppDb.instance.db.query('measurements',orderBy:'id DESC');customers=await AppDb.instance.rows('customers');if(mounted)setState((){});}
 @override void initState(){super.initState();_load();}
 String _customerName(Object? id)=>customers.firstWhere((x)=>x['id']==id,orElse:()=>{})['name']?.toString()??'Unknown customer';
 @override Widget build(BuildContext c){
  final visible=rows.where((r)=>(r['garment'].toString()+' '+_customerName(r['customer_id'])).toLowerCase().contains(search.toLowerCase())).toList();
  return Scaffold(appBar:AppBar(title:const Text('All measurements')),
   floatingActionButton:FloatingActionButton.extended(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const MeasurementEditor())).then((_)=>_load()),icon:const Icon(Icons.add),label:const Text('Create new')),
   body:Column(children:[Padding(padding:const EdgeInsets.all(12),child:TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search customer or garment'),onChanged:(v)=>setState(()=>search=v))),
    Expanded(child:visible.isEmpty?empty('No measurements found. Tap Create New to add one.'):ListView.builder(itemCount:visible.length,itemBuilder:(ctx,i){final r=visible[i];return MeasurementRecordCard(record:r,customerName:_customerName(r['customer_id']),onEdit:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>MeasurementEditor(recordId:r['id'] as int))).then((_)=>_load()));}))
   ]));
 }
}
class MeasurementRecordCard extends StatelessWidget{
 final Map<String,Object?> record;final String customerName;final VoidCallback onEdit;
 const MeasurementRecordCard({super.key,required this.record,required this.customerName,required this.onEdit});
 @override Widget build(BuildContext c){
  Map<String,dynamic> data={};try{data=Map<String,dynamic>.from(jsonDecode((record['data']??'{}').toString()) as Map);}catch(_){}
  final preview=data.entries.where((e)=>e.value.toString().trim().isNotEmpty).take(4).map((e)=>e.key+': '+e.value.toString()).join(' · ');
  return Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.straighten)),title:Text(customerName+' · '+(record['garment']??'Garment').toString()),subtitle:Text(dateTimeText(record['created'])+' · '+(record['unit']??'Inches').toString()+'\n'+preview,maxLines:3,overflow:TextOverflow.ellipsis),isThreeLine:true,trailing:IconButton(tooltip:'Edit measurement',onPressed:onEdit,icon:const Icon(Icons.edit_outlined)),onTap:onEdit));
 }
}
class MeasurementEditor extends StatefulWidget{
 final int? recordId;final int? customerId;
 const MeasurementEditor({super.key,this.recordId,this.customerId});
 @override State<MeasurementEditor> createState()=>_MeasurementEditorState();
}
class _MeasurementEditorState extends State<MeasurementEditor>{
 List<Map<String,Object?>> customers=[],types=[],fields=[];int? customerId;String garment='',unit='Inches';
 final notes=TextEditingController();final Map<String,TextEditingController> values={};bool loading=true;
 @override void initState(){super.initState();_init();}
 @override void dispose(){for(final v in values.values){v.dispose();}notes.dispose();super.dispose();}
 Future<void> _init()async{
  customers=await AppDb.instance.rows('customers');types=await AppDb.instance.db.query('garment_types',orderBy:'name COLLATE NOCASE');
  if(types.isEmpty){for(final n in ['Shalwar Kameez','Kurta','Pajama','Coat','Waistcoat','Shalwar','Kameez','Trouser','Sherwani','Blouse','Dress','Uniform','Alteration']){await AppDb.instance.add('garment_types',{'name':n});}types=await AppDb.instance.db.query('garment_types',orderBy:'name COLLATE NOCASE');}
  Map<String,dynamic> saved={};
  if(widget.recordId!=null){final found=await AppDb.instance.db.query('measurements',where:'id=?',whereArgs:[widget.recordId]);if(found.isNotEmpty){final r=found.first;customerId=r['customer_id'] as int?;garment=(r['garment']??'').toString();unit=(r['unit']??'Inches').toString();try{saved=Map<String,dynamic>.from(jsonDecode((r['data']??'{}').toString()) as Map);}catch(_){}}}
  else{customerId=widget.customerId;if(types.isNotEmpty)garment=types.first['name'].toString();}
  await _loadFields(saved);if(mounted)setState(()=>loading=false);
 }
 Future<void> _loadFields([Map<String,dynamic>? saved])async{
  for(final x in values.values){x.dispose();}values.clear();
  fields=await AppDb.instance.db.query('measurement_fields',where:'garment=?',whereArgs:[garment],orderBy:'position ASC,id ASC');
  if(fields.isEmpty&&garment.isNotEmpty){final defs=defaultMeasurementFields(garment);for(var i=0;i<defs.length;i++){await AppDb.instance.add('measurement_fields',{'garment':garment,'name':defs[i],'position':i});}fields=await AppDb.instance.db.query('measurement_fields',where:'garment=?',whereArgs:[garment],orderBy:'position ASC,id ASC');}
  for(final f in fields){final n=f['name'].toString();values[n]=TextEditingController(text:saved == null ? '' : (saved[n]?.toString() ?? ''));}
  notes.text=saved == null ? '' : (saved['Notes']?.toString() ?? '');if(mounted)setState((){});
 }
 Future<void> _save()async{
  if(customerId==null){await notifyUser(context,'Please select a customer.');return;}
  if(garment.trim().isEmpty){await notifyUser(context,'Please select a garment.');return;}
  final data=<String,String>{for(final e in values.entries)e.key:e.value.text.trim(),'Notes':notes.text.trim()};
  if(data.values.every((v)=>v.isEmpty)){await notifyUser(context,'Enter at least one measurement or note.');return;}
  final row={'customer_id':customerId,'garment':garment,'unit':unit,'data':jsonEncode(data),'created':DateTime.now().toIso8601String()};
  if(widget.recordId==null){await AppDb.instance.add('measurements',row);}else{await AppDb.instance.db.update('measurements',row,where:'id=?',whereArgs:[widget.recordId]);}
  if(mounted){await notifyUser(context,widget.recordId==null?'Measurement saved.':'Measurement updated.');if(mounted)Navigator.pop(context);}
 }
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text(widget.recordId==null?'Create new measurement':'Edit measurement')),
  body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
   DropdownButtonFormField<int>(value:customers.any((x)=>x['id']==customerId)?customerId:null,decoration:const InputDecoration(labelText:'Customer'),items:customers.map((x)=>DropdownMenuItem<int>(value:x['id'] as int,child:Text((x['customer_code']??'').toString()+' · '+x['name'].toString()))).toList(),onChanged:(v)=>setState(()=>customerId=v)),
   const SizedBox(height:10),
   DropdownButtonFormField<String>(value:types.any((x)=>x['name']==garment)?garment:null,decoration:const InputDecoration(labelText:'Garment / suit'),items:types.map((x)=>DropdownMenuItem<String>(value:x['name'].toString(),child:Text(x['name'].toString()))).toList(),onChanged:(v)async{if(v!=null){garment=v;await _loadFields();}}),
   const SizedBox(height:10),
   DropdownButtonFormField<String>(value:unit,decoration:const InputDecoration(labelText:'Unit'),items:const [DropdownMenuItem(value:'Inches',child:Text('Inches')),DropdownMenuItem(value:'Centimeters',child:Text('Centimeters'))],onChanged:(v)=>setState(()=>unit=v??'Inches')),
   const SizedBox(height:12),const Text('Measurements',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
   ...fields.map((f){final n=f['name'].toString();return Padding(padding:const EdgeInsets.only(top:9),child:TextField(controller:values[n],keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:n,suffixText:unit=='Inches'?'in':'cm')));}),
   const SizedBox(height:10),TextField(controller:notes,maxLines:3,decoration:const InputDecoration(labelText:'Notes / stitching instructions')),
   const SizedBox(height:18),FilledButton.icon(onPressed:_save,icon:const Icon(Icons.save),label:const Text('Save measurement'))
  ]));
}

class MeasurementFieldsPage extends StatefulWidget {
  const MeasurementFieldsPage({super.key});
  @override State<MeasurementFieldsPage> createState()=>_MeasurementFieldsPageState();
}
class _MeasurementFieldsPageState extends State<MeasurementFieldsPage>{
  List<Map<String,Object?>> rows=[];
  List<Map<String,Object?>> types=[];
  String selected='';
  final name=TextEditingController();
  Future<void> _load()async{
    types=await AppDb.instance.db.query('garment_types',orderBy:'name COLLATE NOCASE');
    if(types.isNotEmpty&&!types.any((r)=>r['name']==selected))selected=types.first['name'].toString();
    rows=selected.isEmpty?[]:await AppDb.instance.db.query('measurement_fields',where:'garment=?',whereArgs:[selected],orderBy:'position ASC,id ASC');
    if(mounted)setState((){});
  }
  @override void initState(){super.initState();_load();}
  @override void dispose(){name.dispose();super.dispose();}
  Future<void> _add()async{
    final v=name.text.trim();if(v.isEmpty)return;
    if(rows.any((r)=>r['name'].toString().toLowerCase()==v.toLowerCase())){await notifyUser(context,'This measurement field already exists for this garment.');return;}
     await AppDb.instance.add('measurement_fields',{'garment':selected,'name':v,'position':rows.length});name.clear();await _load();
  }
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Manage measurement fields')),body:ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Choose a garment category to manage its own measurement fields.'),
     DropdownButtonFormField<String>(value:types.any((r)=>r['name']==selected)?selected:null,decoration:const InputDecoration(labelText:'Garment category'),items:types.map((r)=>DropdownMenuItem<String>(value:r['name'].toString(),child:Text(r['name'].toString()))).toList(),onChanged:(v){if(v!=null){selected=v;_load();}}),
     TextField(controller:name,decoration:InputDecoration(labelText:'New field for $selected',suffixIcon:IconButton(onPressed:selected.isEmpty?null:_add,icon:const Icon(Icons.add_circle)))),
    const SizedBox(height:10),
    ...rows.map((r)=>Card(child:ListTile(title:Text(r['name'].toString()),trailing:PopupMenuButton<String>(onSelected:(v)async{
      if(v=='delete'){await AppDb.instance.db.delete('measurement_fields',where:'id=?',whereArgs:[r['id']]);await _load();}
      if(v=='rename'){
        final ctl=TextEditingController(text:r['name'].toString());
        final ok=await showDialog<bool>(context:context,builder:(dc)=>AlertDialog(title:const Text('Rename measurement'),content:TextField(controller:ctl,decoration:const InputDecoration(labelText:'Field name')),actions:[TextButton(onPressed:()=>Navigator.pop(dc,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dc,true),child:const Text('Save'))]));
        if(ok==true&&ctl.text.trim().isNotEmpty){await AppDb.instance.db.update('measurement_fields',{'name':ctl.text.trim()},where:'id=?',whereArgs:[r['id']]);await _load();}
        ctl.dispose();
      }
    },itemBuilder:(_)=>const [PopupMenuItem(value:'rename',child:Text('Rename')),PopupMenuItem(value:'delete',child:Text('Remove'))])))),
  ]));
}

class GarmentTypesPage extends StatefulWidget {
  const GarmentTypesPage({super.key});
  @override State<GarmentTypesPage> createState()=>_GarmentTypesPageState();
}
class _GarmentTypesPageState extends State<GarmentTypesPage>{
  List<Map<String,Object?>> rows=[];
  final name=TextEditingController();
  Future<void> _load()async{rows=await AppDb.instance.db.query('garment_types',orderBy:'name COLLATE NOCASE');if(mounted)setState((){});}
  @override void initState(){super.initState();_load();}
  @override void dispose(){name.dispose();super.dispose();}
  Future<void> _add()async{
    final v=name.text.trim();if(v.isEmpty)return;
    try{await AppDb.instance.add('garment_types',{'name':v});name.clear();await _load();}
    catch(_){await notifyUser(context,'This garment category already exists.');}
  }
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Garment categories')),body:ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Each garment category has its own measurement fields in Customer Measurements.'),
    TextField(controller:name,decoration:InputDecoration(labelText:'Add garment / category',hintText:'e.g. Sherwani, Waistcoat',suffixIcon:IconButton(onPressed:_add,icon:const Icon(Icons.add_circle)))),
    const SizedBox(height:10),
    ...rows.map((r)=>Card(child:ListTile(title:Text(r['name'].toString()),trailing:IconButton(icon:const Icon(Icons.delete_outline,color:Colors.red),onPressed:()async{await AppDb.instance.db.delete('garment_types',where:'id=?',whereArgs:[r['id']]);await _load();}))))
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
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(top:9),child:TextField(controller:c,keyboardType:const {'Quantity','Low stock level'}.contains(label)?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Add stock')),body:ListView(padding:const EdgeInsets.all(16),children:[
    field('Item name',name),
    DropdownButtonFormField<String>(initialValue:category,items:['Fabric','Thread','Buttons','Zippers','Needles','Lace','Lining','Embroidery','Packaging','Other'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>category=v!)),
    field('Quantity',qty),field('Unit',unit),field('Low stock level',min),
    FilledButton(onPressed:()async{
      if(name.text.trim().isEmpty)return;
      final stockId=await AppDb.instance.add('stock',{'name':name.text,'category':category,'qty':double.tryParse(qty.text)??0,'unit':unit.text,'min_qty':double.tryParse(min.text)??0,'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String()});
      await logAction('Created','Stock',stockId,name.text);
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
    link(c,'Tailor AI',Icons.auto_awesome,const AiAssistantPage()),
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
        await AppDb.instance.add('designs',{'name':name.text,'category':category.text,'details':details.text,'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String()});
      }else{
        await AppDb.instance.add('workers',{'name':name.text,'role':category.text,'rate':0,'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String()});
      }
      if(mounted)Navigator.pop(c);
    },child:const Text('Save')),
  ]));
}

class AccountsPage extends StatefulWidget{const AccountsPage({super.key});@override State<AccountsPage> createState()=>_AccountsPageState();}
class _AccountsPageState extends State<AccountsPage>{
  double paid=0,spent=0; List<Map<String,Object?>> payments=[],expenses=[];
  Future<void> load()async{paid=await AppDb.instance.sum('payments');spent=await AppDb.instance.sum('expenses');payments=await AppDb.instance.rows('payments');expenses=await AppDb.instance.rows('expenses');if(mounted)setState((){});}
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
    ...payments.map((p)=>Card(child:ListTile(onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>PaymentDetailsPage(payment:p))),title:Text((p['payer_name']??'Unknown payer').toString(),style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),subtitle:Text('${p['kind']??'Payment'} · ${p['method']??'Cash'} · ${dateTimeText(p['created'])}'),leading:const Icon(Icons.arrow_downward,color:Colors.green),trailing:Column(mainAxisAlignment:MainAxisAlignment.center,children:[const Text('RECEIVED',style:TextStyle(color:Colors.green,fontWeight:FontWeight.bold,fontSize:10)),Text(money(p['amount'] as num),style:const TextStyle(color:Colors.green,fontWeight:FontWeight.bold))])))),
    const Divider(height:28),const Text('Expense history',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
    ...expenses.map((e)=>Card(child:ListTile(onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>ExpenseDetailsPage(expense:e))),title:Text((e['title']??'Expense').toString(),style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),subtitle:Text('${e['category']??'Other'} · ${dateTimeText(e['created'])}'),leading:const Icon(Icons.arrow_upward,color:Colors.red),trailing:Column(mainAxisAlignment:MainAxisAlignment.center,children:[const Text('EXPENSE',style:TextStyle(color:Colors.red,fontWeight:FontWeight.bold,fontSize:10)),Text('-${money(e['amount'] as num)}',style:const TextStyle(color:Colors.red,fontWeight:FontWeight.bold))])))),

  ]));
}


class PaymentDetailsPage extends StatelessWidget{
 final Map<String,Object?> payment; const PaymentDetailsPage({super.key,required this.payment});
 @override Widget build(BuildContext c){final p=payment;final received=(p['payer_name']??'Unknown payer').toString();return Scaffold(appBar:AppBar(title:const Text('Payment details'),actions:[IconButton(icon:const Icon(Icons.share),onPressed:()async{await sharePaymentReceipt(p);})]),body:ListView(padding:const EdgeInsets.all(16),children:[
 Center(child:Column(children:[Text(received,style:const TextStyle(fontSize:26,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const SizedBox(height:8),const Text('RECEIVED',style:TextStyle(color:Colors.green,fontWeight:FontWeight.bold,fontSize:16)),Text(money(p['amount'] as num),style:const TextStyle(color:Colors.green,fontWeight:FontWeight.bold,fontSize:28))])),
 const Divider(height:30),detailRow('Payment ID','PAY-${p['id']}'),detailRow('Date & time',dateTimeText(p['created'])),detailRow('Received from',received),detailRow('Customer ID',(p['customer_id']??'Non-customer').toString()),detailRow('Payment category',(p['kind']??'Payment').toString()),detailRow('Payment method',(p['method']??'Cash').toString()),detailRow('Order ID',(p['order_id']??'Account payment').toString()),detailRow('Source',(p['source']??'—').toString()),detailRow('Purpose / details',(p['details']??'—').toString()),detailRow('Recorded by',(p['actor']??'Owner').toString()),detailRow('Last updated',dateTimeText(p['updated'])),
 ]));}
}
class ExpenseDetailsPage extends StatelessWidget{
 final Map<String,Object?> expense; const ExpenseDetailsPage({super.key,required this.expense});
 @override Widget build(BuildContext c){final e=expense;return Scaffold(appBar:AppBar(title:const Text('Expense details')),body:ListView(padding:const EdgeInsets.all(16),children:[
 Center(child:Column(children:[Text((e['title']??'Expense').toString(),style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const SizedBox(height:8),const Text('EXPENSE',style:TextStyle(color:Colors.red,fontWeight:FontWeight.bold,fontSize:16)),Text('-${money(e['amount'] as num)}',style:const TextStyle(color:Colors.red,fontWeight:FontWeight.bold,fontSize:28))])),
 const Divider(height:30),detailRow('Expense ID','EXP-${e['id']}'),detailRow('Date & time',dateTimeText(e['created'])),detailRow('Expense title',(e['title']??'—').toString()),detailRow('Category / used for',(e['category']??'—').toString()),detailRow('Details',(e['details']??'—').toString()),detailRow('Recorded by',(e['actor']??'Owner').toString()),detailRow('Last updated',dateTimeText(e['updated'])),
 ]));}
}
Widget detailRow(String label,String value)=>ListTile(contentPadding:EdgeInsets.zero,title:Text(label,style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text(value,style:const TextStyle(fontSize:16)));

class MoneyForm extends StatefulWidget{final bool isPayment;final int? initialCustomerId;const MoneyForm({super.key,required this.isPayment,this.initialCustomerId});@override State<MoneyForm> createState()=>_MoneyFormState();}
class _MoneyFormState extends State<MoneyForm>{
 final title=TextEditingController(),amount=TextEditingController(),payer=TextEditingController(),source=TextEditingController(),details=TextEditingController();
 String category='Other income',method='Cash',payerType='Customer';int? customerId,orderId;
 List<Map<String,Object?>> customers=[],orders=[];
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{customers=await AppDb.instance.rows('customers');orders=await AppDb.instance.rows('orders');if(widget.initialCustomerId!=null){customerId=widget.initialCustomerId;payerType='Customer';final matches=customers.where((x)=>x['id']==customerId);if(matches.isNotEmpty)payer.text=matches.first['name'].toString();}if(mounted)setState((){});}
 List<Map<String,Object?>> get linkedOrders=>orders.where((o)=>customerId!=null&&o['customer_id']==customerId).toList();
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text(widget.isPayment?'Record payment':'Record expense')),body:ListView(padding:const EdgeInsets.all(16),children:[
 if(!widget.isPayment)...[TextField(controller:title,decoration:const InputDecoration(labelText:'Expense title')),TextField(controller:details,decoration:const InputDecoration(labelText:'Expense details / kis kaam mein use huay?'),maxLines:2)],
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
 final id=await AppDb.instance.add('payments',{'amount':value,'method':method,'kind':category,'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String(),'customer_id':customerId,'order_id':orderId,'payer_name':payer.text.trim(),'source':payerType=='Customer'?'Customer':source.text.trim(),'details':details.text.trim(),'actor':'Owner'});
 await logAction('Recorded','Payment',id,'Amount: '+money(value));
 if(orderId!=null){final rows=await AppDb.instance.db.query('orders',where:'id=?',whereArgs:[orderId]);if(rows.isNotEmpty){final o=rows.first;final adv=(o['advance'] as num).toDouble()+value;final bal=((o['total'] as num).toDouble()-adv).clamp(0,double.infinity).toDouble();await AppDb.instance.db.update('orders',{'advance':adv,'balance':bal,'updated':DateTime.now().toIso8601String()},where:'id=?',whereArgs:[orderId]);}}
 final payment=(await AppDb.instance.db.query('payments',where:'id=?',whereArgs:[id])).first;final receipt=await createPaymentReceiptImage(payment,await readSettings());
 if(mounted)await showDialog<void>(context:c,builder:(dc)=>AlertDialog(title:const Text('Payment recorded'),content:Column(mainAxisSize:MainAxisSize.min,children:[const Text('Payment receipt with shop logo has been saved on this phone. You can share it now or share it again from Payment History.'),const SizedBox(height:10),ConstrainedBox(constraints:const BoxConstraints(maxHeight:250),child:Image.file(receipt))]),actions:[TextButton(onPressed:()async{await sharePaymentReceipt(payment);},child:const Text('Share receipt')),TextButton(onPressed:()=>notifyUser(dc,'Receipt is saved on this phone.'),child:const Text('Saved receipt')),FilledButton(onPressed:()=>Navigator.pop(dc),child:const Text('Done'))]));
 }else{if(title.text.trim().isEmpty){await notifyUser(c,'Enter expense title.');return;}final expenseId=await AppDb.instance.add('expenses',{'title':title.text,'category':category,'amount':value,'created':DateTime.now().toIso8601String(),'updated':DateTime.now().toIso8601String(),'details':details.text.trim(),'actor':'Owner'});await logAction('Created','Expense',expenseId,title.text+' · '+details.text.trim());}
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
      final tables=['customers','orders','stock','measurements','measurement_fields','garment_types','order_statuses','payments','expenses','designs','workers','settings'];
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

class BasicSettingsPage extends StatelessWidget {
  const BasicSettingsPage({super.key});
  Widget _link(BuildContext c,String title,String subtitle,IconData icon,Widget page)=>Card(child:ListTile(
    leading:Icon(icon,color:violet),title:Text(title),subtitle:Text(subtitle),trailing:const Icon(Icons.chevron_right),
    onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>page))));
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Basic settings')),body:ListView(padding:const EdgeInsets.all(14),children:[
    const Padding(padding:EdgeInsets.all(8),child:Text('Manage the main lists used throughout the app from one place.')),
    _link(c,'Measurement fields','Add, rename or remove Galla, Bazoo, Teera and other measurements.',Icons.straighten,const MeasurementFieldsPage()),
    _link(c,'Garment categories','Manage Shalwar Kameez, Kurta, Pajama, Coat and other order items.',Icons.checkroom,const GarmentTypesPage()),
    _link(c,'Order statuses','Manage New, Cutting, Stitching, Trial, Ready and other workflow stages.',Icons.list_alt,const OrderStatusesPage()),
    _link(c,'Slip settings','Customize order slips, payment receipts and customer statements with live preview.',Icons.receipt_long,const SlipSettingsPage()),
  ]));
}

class OrderStatusesPage extends StatefulWidget {
  const OrderStatusesPage({super.key});
  @override State<OrderStatusesPage> createState()=>_OrderStatusesPageState();
}
class _OrderStatusesPageState extends State<OrderStatusesPage>{
  List<Map<String,Object?>> rows=[];
  final name=TextEditingController();
  Future<void> _load()async{
    rows=await AppDb.instance.db.query('order_statuses',orderBy:'position ASC,id ASC');
    if(rows.isEmpty){
      for(final n in ['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready']){await AppDb.instance.add('order_statuses',{'name':n,'position':rows.length});}
      rows=await AppDb.instance.db.query('order_statuses',orderBy:'position ASC,id ASC');
    }
    if(mounted)setState((){});
  }
  @override void initState(){super.initState();_load();}
  @override void dispose(){name.dispose();super.dispose();}
  Future<void> _add()async{
    final v=name.text.trim();if(v.isEmpty)return;
    if(rows.any((r)=>r['name'].toString().toLowerCase()==v.toLowerCase())){await notifyUser(context,'This status already exists.');return;}
    await AppDb.instance.add('order_statuses',{'name':v,'position':rows.length});name.clear();await _load();
  }
  @override
  Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Order status settings')),body:ListView(padding:const EdgeInsets.all(14),children:[
    const Text('These statuses appear in the New Order form.'),
    TextField(controller:name,decoration:InputDecoration(labelText:'Add new status',suffixIcon:IconButton(onPressed:_add,icon:const Icon(Icons.add_circle)))),
    const SizedBox(height:10),
    ...rows.map((r)=>Card(child:ListTile(title:Text(r['name'].toString()),trailing:PopupMenuButton<String>(onSelected:(v)async{
      if(v=='remove'){await AppDb.instance.db.delete('order_statuses',where:'id=?',whereArgs:[r['id']]);await _load();}
      if(v=='rename'){
        final ctl=TextEditingController(text:r['name'].toString());
        final ok=await showDialog<bool>(context:context,builder:(dc)=>AlertDialog(title:const Text('Rename status'),content:TextField(controller:ctl,decoration:const InputDecoration(labelText:'Status name')),actions:[TextButton(onPressed:()=>Navigator.pop(dc,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(dc,true),child:const Text('Save'))]));
        if(ok==true&&ctl.text.trim().isNotEmpty){await AppDb.instance.db.update('order_statuses',{'name':ctl.text.trim()},where:'id=?',whereArgs:[r['id']]);await _load();}
        ctl.dispose();
      }
    },itemBuilder:(_)=>const [PopupMenuItem(value:'rename',child:Text('Rename')),PopupMenuItem(value:'remove',child:Text('Remove'))])))),
  ]));
}


class SlipSettingsPage extends StatefulWidget{const SlipSettingsPage({super.key});@override State<SlipSettingsPage> createState()=>_SlipSettingsPageState();}
class _SlipSettingsPageState extends State<SlipSettingsPage>{
 String type='order',align='Center',fontFamily='monospace',logoAlign='Center';
 final headingText=TextEditingController(),thanksText=TextEditingController(),footerText=TextEditingController();
 double fontSize=22,left=28,right=28,top=22,bottom=12,lineSpace=5,logoWidth=190,logoHeight=84,logoGap=20;
 Future<File>? preview;
 final types={'order':'Order slip','payment':'Payment receipt','statement':'Customer statement'};
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{final s=await readSettings();_apply(s);_loadText(s);_refresh();}
 void _loadText(Map<String,String>s){headingText.text=slipSetting(s,type,'heading',type=='order'?'                 RECEIPT / ORDER SLIP':type=='payment'?'                 PAYMENT RECEIPT':'CUSTOMER ACCOUNT STATEMENT');thanksText.text=slipSetting(s,type,'thanks',type=='order'?'          THANK YOU FOR YOUR BUSINESS!':type=='payment'?'          THANK YOU FOR YOUR PAYMENT!':'');footerText.text=slipSetting(s,type,'footer',type=='order'?'              Please visit again.':type=='statement'?'Thank you for choosing us.':'');}
 void _apply(Map<String,String>s){type=type;align=slipSetting(s,type,'align',type=='statement'?'Left':'Center');fontFamily=slipSetting(s,type,'font_family',type=='statement'?'sans-serif':'monospace');logoAlign=slipSetting(s,type,'logo_align','Center');fontSize=slipNum(s,type,'font_size',type=='statement'?21:22);left=slipNum(s,type,'left',type=='statement'?34:28);right=slipNum(s,type,'right',type=='statement'?34:28);top=slipNum(s,type,'top',type=='statement'?30:22);bottom=slipNum(s,type,'bottom',type=='statement'?24:12);lineSpace=slipNum(s,type,'line_space',type=='statement'?13:5);logoWidth=slipNum(s,type,'logo_width',type=='payment'?150:190);logoHeight=slipNum(s,type,'logo_height',type=='payment'?90:84);logoGap=slipNum(s,type,'logo_gap',type=='payment'?10:20);}
 Map<String,String> _previewSettings(){final m=Map<String,String>.from(_saved)..addAll({'slip_${type}_align':align,'slip_${type}_font_family':fontFamily,'slip_${type}_logo_align':logoAlign,'slip_${type}_font_size':fontSize.toString(),'slip_${type}_left':left.toString(),'slip_${type}_right':right.toString(),'slip_${type}_top':top.toString(),'slip_${type}_bottom':bottom.toString(),'slip_${type}_line_space':lineSpace.toString(),'slip_${type}_logo_width':logoWidth.toString(),'slip_${type}_logo_height':logoHeight.toString(),'slip_${type}_logo_gap':logoGap.toString(),'slip_${type}_heading':headingText.text,'slip_${type}_thanks':thanksText.text,'slip_${type}_footer':footerText.text});return m;}
 Map<String,String> _saved={};
 Future<void> _refresh()async{_saved=await readSettings();final s=_previewSettings();final sampleCustomer=<String,Object?>{'id':1,'customer_code':'CUS-00001','name':'Sample Customer','phone':'03001234567'};final sampleOrder=<String,Object?>{'id':1,'number':'ORD-00001','item':'Shalwar Kameez','category':'Stitching','qty':1,'total':3500.0,'subtotal':3500.0,'discount':0.0,'advance':1500.0,'balance':2000.0,'status':'Stitching','delivery':DateTime.now().toIso8601String(),'created':DateTime.now().toIso8601String(),'notes':'Sample preview'};final samplePayment=<String,Object?>{'id':1,'payer_name':'Sample Customer','source':'Customer','customer_id':1,'order_id':1,'kind':'Advance','method':'Cash','amount':1500.0,'details':'Sample payment','created':DateTime.now().toIso8601String()};File file;if(type=='payment'){file=await createPaymentReceiptImage(samplePayment,s);}else if(type=='statement'){file=await createCustomerStatementImage(sampleCustomer,[sampleOrder],[samplePayment],3500,0,1500,2000,s);}else{file=await createReceiptImage(sampleOrder,sampleCustomer,s);}if(mounted)setState(()=>preview=Future.value(file));}
 void _change(VoidCallback fn){setState(fn);_refresh();}
 Future<void> _save()async{final values=_previewSettings();for(final e in values.entries.where((e)=>e.key.startsWith('slip_'))){await AppDb.instance.db.insert('settings',{'key':e.key,'value':e.value},conflictAlgorithm:ConflictAlgorithm.replace);}if(mounted)await notifyUser(context,'Slip settings saved.');}
 Widget _slider(String label,double value,double min,double max,ValueChanged<double> onChanged,{int divisions=20})=>Padding(padding:const EdgeInsets.only(top:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(label),Text(value.toStringAsFixed(0),style:const TextStyle(fontWeight:FontWeight.bold))]),Slider(value:value.clamp(min,max),min:min,max:max,divisions:divisions,onChanged:onChanged)]));
 @override void dispose(){headingText.dispose();thanksText.dispose();footerText.dispose();super.dispose();}
 @override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:const Text('Slip settings'),actions:[IconButton(onPressed:_refresh,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(14),children:[
  const Text('Har slip ki settings alag save hoti hain. Changes preview mein foran nazar aayengi.',style:TextStyle(fontSize:13)),
  const SizedBox(height:12),
  DropdownButtonFormField<String>(value:type,decoration:const InputDecoration(labelText:'Select slip'),items:types.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:(v)async{if(v==null)return;_saved=await readSettings();setState((){type=v;_apply(_saved);_loadText(_saved);});_refresh();}),
  const SizedBox(height:14),const Text('Live preview',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
  Container(height:330,alignment:Alignment.topCenter,margin:const EdgeInsets.only(top:8,bottom:14),padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:Colors.grey.shade200,borderRadius:BorderRadius.circular(14)),child:preview==null?const Center(child:CircularProgressIndicator()):FutureBuilder<File>(future:preview,builder:(c,s)=>s.hasData?InteractiveViewer(child:Image.file(s.data!,fit:BoxFit.contain)):const Center(child:CircularProgressIndicator()))),
  const Text('Text design',style:TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
  _slider('Font size',fontSize,12,36,(v)=>_change(()=>fontSize=v)),
  DropdownButtonFormField<String>(value:fontFamily,decoration:const InputDecoration(labelText:'Font style'),items:const [DropdownMenuItem(value:'monospace',child:Text('Monospace')),DropdownMenuItem(value:'sans-serif',child:Text('Sans serif')),DropdownMenuItem(value:'serif',child:Text('Serif'))],onChanged:(v)=>_change(()=>fontFamily=v??'monospace')),
  DropdownButtonFormField<String>(value:align,decoration:const InputDecoration(labelText:'Text alignment'),items:const [DropdownMenuItem(value:'Left',child:Text('Left')),DropdownMenuItem(value:'Center',child:Text('Center')),DropdownMenuItem(value:'Right',child:Text('Right'))],onChanged:(v)=>_change(()=>align=v??'Center')),
  const Divider(height:26),const Text('Custom text / wording',style:TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
  TextField(controller:headingText,decoration:const InputDecoration(labelText:'Slip heading / title'),onChanged:(_)=>_refresh()),
  if(type!='statement')TextField(controller:thanksText,decoration:const InputDecoration(labelText:'Thank-you message'),onChanged:(_)=>_refresh()),
  if(type!='payment')TextField(controller:footerText,decoration:const InputDecoration(labelText:'Footer message'),onChanged:(_)=>_refresh()),
  const Text('In messages ko apni shop ke mutabiq likhein. Khali chhorne par message print nahi hoga.',style:TextStyle(fontSize:12)),
  const Divider(height:26),const Text('Slip spacing and margins',style:TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
  _slider('Left margin',left,4,90,(v)=>_change(()=>left=v)),_slider('Right margin',right,4,90,(v)=>_change(()=>right=v)),
  _slider('Top margin',top,0,100,(v)=>_change(()=>top=v)),_slider('Bottom margin',bottom,0,100,(v)=>_change(()=>bottom=v)),
  _slider('Line spacing',lineSpace,0,30,(v)=>_change(()=>lineSpace=v)),
  const Divider(height:26),const Text('Logo settings',style:TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
  DropdownButtonFormField<String>(value:logoAlign,decoration:const InputDecoration(labelText:'Logo position'),items:const [DropdownMenuItem(value:'Left',child:Text('Left')),DropdownMenuItem(value:'Center',child:Text('Center')),DropdownMenuItem(value:'Right',child:Text('Right'))],onChanged:(v)=>_change(()=>logoAlign=v??'Center')),
  _slider('Logo width',logoWidth,40,300,(v)=>_change(()=>logoWidth=v)),_slider('Logo height',logoHeight,30,180,(v)=>_change(()=>logoHeight=v)),_slider('Space below logo',logoGap,0,60,(v)=>_change(()=>logoGap=v)),
  const SizedBox(height:16),FilledButton.icon(onPressed:_save,icon:const Icon(Icons.save),label:const Text('Save this slip settings')),
 ]));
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
    Card(child:ListTile(leading:const Icon(Icons.tune,color:violet),title:const Text('Basic settings'),subtitle:const Text('Measurement fields, garment categories and order statuses'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const BasicSettingsPage())))),
    if (logoPath != null && File(logoPath!).existsSync()) Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Image.file(File(logoPath!),height:110,fit:BoxFit.contain)),
    OutlinedButton.icon(onPressed:pickLogo,icon:const Icon(Icons.image),label:const Text('Choose shop logo')),
    TextField(controller:shop,decoration:const InputDecoration(labelText:'Shop name')), 
    TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Phone / WhatsApp')), 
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
