import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ShopDb.instance.open();
  runApp(const TailorApp());
}

const navy = Color(0xFF14213D);
const purple = Color(0xFF7657C8);
const gold = Color(0xFFD6AE58);
final fmt = NumberFormat('#,##0.00');

class ShopDb {
  ShopDb._();
  static final instance = ShopDb._();
  late Database db;

  Future<void> open() async {
    final root = await getDatabasesPath();
    db = await openDatabase(p.join(root, 'tailor_master_pro.db'), version: 1,
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,phone TEXT,whatsapp TEXT,address TEXT,gender TEXT,notes TEXT)');
        await d.execute('CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT,number TEXT,item TEXT,category TEXT,qty INTEGER,total REAL,advance REAL,balance REAL,status TEXT,delivery TEXT,notes TEXT)');
        await d.execute('CREATE TABLE stock(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,category TEXT,qty REAL,unit TEXT,min_qty REAL,buy REAL)');
        await d.execute('CREATE TABLE measurements(id INTEGER PRIMARY KEY AUTOINCREMENT,customer_id INTEGER,garment TEXT,unit TEXT,data TEXT,created TEXT)');
        await d.execute('CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT,amount REAL,method TEXT,kind TEXT,created TEXT)');
        await d.execute('CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT,title TEXT,category TEXT,amount REAL,created TEXT)');
        await d.execute('CREATE TABLE designs(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,category TEXT,details TEXT)');
        await d.execute('CREATE TABLE workers(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,role TEXT,rate REAL)');
        await d.execute('CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT)');
        await d.insert('settings', {'key':'shop','value':'Tailor Master Pro'});
      });
  }

  Future<List<Map<String,Object?>>> list(String table) =>
      db.query(table, orderBy: table == 'settings' ? null : 'id DESC');

  Future<int> add(String table, Map<String,Object?> values) =>
      db.insert(table, values);

  Future<double> sum(String table) async {
    final r = await db.rawQuery('SELECT COALESCE(SUM(amount),0) AS n FROM ' + table);
    return (r.first['n'] as num).toDouble();
  }
}

String today() => DateFormat('yyyy-MM-dd').format(DateTime.now());
String dateText(Object? v) {
  if (v == null) return '—';
  final d = DateTime.tryParse(v.toString());
  return d == null ? v.toString() : DateFormat('dd MMM yyyy').format(d);
}
Future<void> message(BuildContext c, String s) async {
  await ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(s))).closed;
}
Widget empty(String s) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s)));
Widget stat(String title, String value, IconData icon, Color color) => Container(
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(color: color.withOpacity(.09), borderRadius: BorderRadius.circular(16)),
  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: color), const SizedBox(height: 8),
    Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    Text(title, style: const TextStyle(fontSize: 12)),
  ]),
);

class TailorApp extends StatelessWidget {
  const TailorApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Tailor Master Pro',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: purple, primary: navy, secondary: gold),
      scaffoldBackgroundColor: const Color(0xFFF5F6FA),
      appBarTheme: const AppBarTheme(backgroundColor: navy, foregroundColor: Colors.white),
      cardTheme: CardThemeData(color: Colors.white, elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    ),
    home: const MainTabs(),
  );
}

class MainTabs extends StatefulWidget {
  const MainTabs({super.key});
  @override
  State<MainTabs> createState() => _MainTabsState();
}
class _MainTabsState extends State<MainTabs> {
  int index = 0;
  final pages = const [Dashboard(), OrderList(), CustomerList(), StockList(), MoreMenu()];
  @override
  Widget build(BuildContext context) => Scaffold(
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

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}
class _DashboardState extends State<Dashboard> {
  int orders = 0, pending = 0, customers = 0, low = 0;
  double paid = 0, spent = 0, balance = 0;
  bool loading = true;

  Future<void> load() async {
    final db = ShopDb.instance;
    final os = await db.list('orders');
    final cs = await db.list('customers');
    final ss = await db.list('stock');
    final p = await db.sum('payments');
    final e = await db.sum('expenses');
    if (!mounted) return;
    setState(() {
      orders = os.where((x) => x['delivery'] != null && x['delivery'].toString().startsWith(today())).length;
      pending = os.where((x) => !['Delivered','Cancelled'].contains(x['status'])).length;
      customers = cs.length;
      low = ss.where((x) => (x['qty'] as num) <= (x['min_qty'] as num)).length;
      paid = p; spent = e;
      balance = os.fold<double>(0, (a,x) => a + (x['balance'] as num).toDouble());
      loading = false;
    });
  }

  @override
  void initState() { super.initState(); load(); }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(children: [
      Container(
        padding: const EdgeInsets.all(22),
        decoration: const BoxDecoration(color: navy,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('TAILOR MASTER PRO', style: TextStyle(color: gold, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
          const SizedBox(height: 10),
          const Text('Your tailoring shop.\nOne smart workspace.',
            style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(DateFormat('EEEE, dd MMM yyyy').format(DateTime.now()), style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderForm())),
            icon: const Icon(Icons.add), label: const Text('Create new order')),
        ]),
      ),
      if (loading) const LinearProgressIndicator()
      else Padding(
        padding: const EdgeInsets.all(14),
        child: GridView.count(
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2, childAspectRatio: 1.6, crossAxisSpacing: 9, mainAxisSpacing: 9,
          children: [
            stat("Today's due orders", orders.toString(), Icons.today, purple),
            stat('Pending orders', pending.toString(), Icons.pending_actions, Colors.orange),
            stat('Customers', customers.toString(), Icons.people, purple),
            stat('Low stock', low.toString(), Icons.warning, Colors.red),
            stat('Payments', 'PKR ' + fmt.format(paid), Icons.payments, Colors.green),
            stat('Outstanding', 'PKR ' + fmt.format(balance), Icons.account_balance_wallet, Colors.deepOrange),
            stat('Expenses', 'PKR ' + fmt.format(spent), Icons.money_off, Colors.blueGrey),
            stat('Cash movement', 'PKR ' + fmt.format(paid-spent), Icons.analytics, navy),
          ],
        ),
      ),
    ]),
  );
}

class OrderList extends StatefulWidget {
  const OrderList({super.key});
  @override
  State<OrderList> createState() => _OrderListState();
}
class _OrderListState extends State<OrderList> {
  List<Map<String,Object?>> rows = [];
  final statuses = ['New','Measurement Pending','Cutting','Stitching','Finishing','Trial','Alteration','Ready','Delivered','Cancelled'];
  Future<void> load() async { rows = await ShopDb.instance.list('orders'); if (mounted) setState(() {}); }
  @override
  void initState() { super.initState(); load(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Orders')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderForm())).then((_) => load()),
      icon: const Icon(Icons.add), label: const Text('New order')),
    body: rows.isEmpty ? empty('No orders saved yet.') : ListView(
      children: rows.map((row) => Card(child: ListTile(
        title: Text(row['number'].toString() + ' · ' + row['item'].toString()),
        subtitle: Text(row['status'].toString() + ' · Due ' + dateText(row['delivery']) +
          '\nBalance PKR ' + fmt.format(row['balance'])),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            await ShopDb.instance.db.update('orders', {'status':v}, where:'id=?', whereArgs:[row['id']]);
            load();
          },
          itemBuilder: (_) => statuses.map((v) => PopupMenuItem(value:v, child:Text(v))).toList(),
        ),
      ))).toList(),
    ),
  );
}

class OrderForm extends StatefulWidget {
  const OrderForm({super.key});
  @override
  State<OrderForm> createState() => _OrderFormState();
}
class _OrderFormState extends State<OrderForm> {
  final item = TextEditingController();
  final qty = TextEditingController(text:'1');
  final charge = TextEditingController();
  final extra = TextEditingController(text:'0');
  final discount = TextEditingController(text:'0');
  final advance = TextEditingController(text:'0');
  final notes = TextEditingController();
  String category = 'Men';
  String status = 'New';
  DateTime due = DateTime.now().add(const Duration(days:7));
  double get total => (double.tryParse(charge.text) ?? 0) * (int.tryParse(qty.text) ?? 1)
      + (double.tryParse(extra.text) ?? 0) - (double.tryParse(discount.text) ?? 0);

  Widget field(String label, TextEditingController c) => Padding(
    padding: const EdgeInsets.only(top:9),
    child: TextField(controller:c, decoration:InputDecoration(labelText:label)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New order')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      field('Garment / item', item),
      DropdownButtonFormField<String>(
        initialValue: category,
        items: ['Men','Women','Children','Bridal','Alteration','Uniform','Other']
          .map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
        onChanged:(v)=>setState(()=>category=v!),
      ),
      field('Quantity',qty), field('Stitching charge per item',charge),
      field('Additional charges',extra), field('Discount',discount), field('Advance received',advance),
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
          final chosen = await showDatePicker(context:context,initialDate:due,
            firstDate:DateTime.now().subtract(const Duration(days:365)),
            lastDate:DateTime.now().add(const Duration(days:3650)));
          if (chosen != null) setState(()=>due=chosen);
        },
      ),
      field('Special instructions',notes),
      Text('Total PKR ' + fmt.format(total) + ' | Balance PKR ' +
        fmt.format(total-(double.tryParse(advance.text)??0)),
        style: const TextStyle(fontSize:18,fontWeight:FontWeight.bold,color:purple)),
      const SizedBox(height:12),
      FilledButton(onPressed:save,child:const Text('Save order')),
    ]),
  );

  Future<void> save() async {
    final count = Sqflite.firstIntValue(await ShopDb.instance.db.rawQuery('SELECT COUNT(*) FROM orders')) ?? 0;
    final q = int.tryParse(qty.text) ?? 0;
    final a = double.tryParse(advance.text) ?? 0;
    final amount = total;
    if (item.text.trim().isEmpty || q < 1 || amount < 0 || a < 0 || a > amount) {
      await message(context,'Check item, quantity, total and advance.');
      return;
    }
    await ShopDb.instance.db.transaction((tx) async {
      await tx.insert('orders', {
        'number':'TMP-' + DateTime.now().year.toString() + '-' + (count+1).toString().padLeft(5,'0'),
        'item':item.text,'category':category,'qty':q,'total':amount,'advance':a,
        'balance':amount-a,'status':status,'delivery':DateFormat('yyyy-MM-dd').format(due),'notes':notes.text,
      });
      if (a > 0) {
        await tx.insert('payments',{'amount':a,'method':'Cash','kind':'Order advance','created':DateTime.now().toIso8601String()});
      }
    });
    if (mounted) Navigator.pop(context);
  }
}

class CustomerList extends StatefulWidget {
  const CustomerList({super.key});
  @override
  State<CustomerList> createState()=>_CustomerListState();
}
class _CustomerListState extends State<CustomerList> {
  List<Map<String,Object?>> rows=[];
  String search='';
  Future<void> load() async { rows=await ShopDb.instance.list('customers'); if(mounted)setState((){}); }
  @override
  void initState(){super.initState();load();}
  @override
  Widget build(BuildContext context) {
    final shown=rows.where((r)=>(r['name'].toString()+' '+r['phone'].toString()).toLowerCase().contains(search.toLowerCase())).toList();
    return Scaffold(
      appBar:AppBar(title:const Text('Customers')),
      floatingActionButton:FloatingActionButton.extended(
        onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const CustomerForm())).then((_)=>load()),
        icon:const Icon(Icons.add),label:const Text('Add customer')),
      body:Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:TextField(
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search name or phone'),
          onChanged:(v)=>setState(()=>search=v))),
        Expanded(child:shown.isEmpty?empty('No customers found.'):ListView(
          children:shown.map((r)=>Card(child:ListTile(
            leading:CircleAvatar(child:Text(r['name'].toString().substring(0,1).toUpperCase())),
            title:Text(r['name'].toString()),subtitle:Text((r['phone']??'No phone').toString()),
            onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CustomerProfile(customer:r))).then((_)=>load()),
          ))).toList(),
        )),
      ]),
    );
  }
}

class CustomerForm extends StatefulWidget {
  const CustomerForm({super.key});
  @override
  State<CustomerForm> createState()=>_CustomerFormState();
}
class _CustomerFormState extends State<CustomerForm> {
  final name=TextEditingController(),phone=TextEditingController(),whatsapp=TextEditingController(),address=TextEditingController(),notes=TextEditingController();
  String gender='Not specified';
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Add customer')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      field('Full name',name),field('Mobile number',phone),field('WhatsApp',whatsapp),field('Address',address),
      DropdownButtonFormField<String>(initialValue:gender,items:['Not specified','Male','Female','Child'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>gender=v!)),
      field('Notes and preferences',notes),
      FilledButton(onPressed:()async{
        if(name.text.trim().isEmpty){await message(context,'Name is required.');return;}
        await ShopDb.instance.add('customers',{'name':name.text,'phone':phone.text,'whatsapp':whatsapp.text,'address':address.text,'gender':gender,'notes':notes.text});
        if(mounted)Navigator.pop(context);
      },child:const Text('Save customer')),
    ]),
  );
}

class CustomerProfile extends StatelessWidget {
  final Map<String,Object?> customer;
  const CustomerProfile({super.key,required this.customer});
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(customer['name'].toString())),
    body:ListView(children:[
      ListTile(leading:const Icon(Icons.phone),title:Text((customer['phone']??'—').toString())),
      ListTile(leading:const Icon(Icons.location_on),title:Text((customer['address']??'—').toString())),
      ListTile(leading:const Icon(Icons.straighten),title:const Text('Measurements'),subtitle:const Text('Measurement records are stored locally.')),
    ]),
  );
}

class StockList extends StatefulWidget {
  const StockList({super.key});
  @override
  State<StockList> createState()=>_StockListState();
}
class _StockListState extends State<StockList>{
  List<Map<String,Object?>> rows=[];
  Future<void> load()async{rows=await ShopDb.instance.list('stock');if(mounted)setState((){});}
  @override
  void initState(){super.initState();load();}
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Fabric and inventory')),
    floatingActionButton:FloatingActionButton.extended(
      onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const StockForm())).then((_)=>load()),
      icon:const Icon(Icons.add),label:const Text('Add stock')),
    body:rows.isEmpty?empty('Add fabric, thread, buttons and other materials.'):ListView(
      children:rows.map((r)=>Card(child:ListTile(
        title:Text(r['name'].toString()),
        subtitle:Text(r['category'].toString()+' · '+r['qty'].toString()+' '+r['unit'].toString()),
        trailing:Text((r['qty'] as num)<=(r['min_qty'] as num)?'LOW':''),
      ))).toList(),
    ),
  );
}

class StockForm extends StatefulWidget {
  const StockForm({super.key});
  @override
  State<StockForm> createState()=>_StockFormState();
}
class _StockFormState extends State<StockForm>{
  final name=TextEditingController(),qty=TextEditingController(text:'0'),unit=TextEditingController(text:'meters'),min=TextEditingController(text:'0'),buy=TextEditingController(text:'0');
  String category='Fabric';
  Widget field(String label,TextEditingController c)=>Padding(padding:const EdgeInsets.only(top:9),child:TextField(controller:c,decoration:InputDecoration(labelText:label)));
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Add stock item')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      field('Item name',name),
      DropdownButtonFormField<String>(initialValue:category,items:['Fabric','Thread','Buttons','Zippers','Needles','Lace','Lining','Embroidery','Packaging','Other'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>category=v!)),
      field('Quantity',qty),field('Unit',unit),field('Purchase price',buy),field('Low stock level',min),
      const SizedBox(height:12),
      FilledButton(onPressed:()async{
        if(name.text.trim().isEmpty)return;
        await ShopDb.instance.add('stock',{'name':name.text,'category':category,'qty':double.tryParse(qty.text)??0,'unit':unit.text,'buy':double.tryParse(buy.text)??0,'min_qty':double.tryParse(min.text)??0});
        if(mounted)Navigator.pop(context);
      },child:const Text('Save stock')),
    ]),
  );
}

class MoreMenu extends StatelessWidget {
  const MoreMenu({super.key});
  Widget item(BuildContext context,String title,IconData icon,Widget page)=>ListTile(
    leading:Icon(icon,color:purple),title:Text(title),trailing:const Icon(Icons.chevron_right),
    onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>page)));
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Business tools')),
    body:ListView(children:[
      item(context,'Design recipes',Icons.design_services,const GenericRecords(table:'designs',title:'Design recipes')),
      item(context,'Worker records',Icons.engineering,const GenericRecords(table:'workers',title:'Workers')),
      item(context,'Payments and expenses',Icons.account_balance,const Accounts()),
      item(context,'Reports',Icons.bar_chart,const Reports()),
      item(context,'Backup',Icons.backup,const Backup()),
      item(context,'Shop settings',Icons.settings,const ShopSettings()),
    ]),
  );
}

class GenericRecords extends StatefulWidget {
  final String table; final String title;
  const GenericRecords({super.key,required this.table,required this.title});
  @override State<GenericRecords> createState()=>_GenericRecordsState();
}
class _GenericRecordsState extends State<GenericRecords>{
  List<Map<String,Object?>> rows=[];
  Future<void> load()async{rows=await ShopDb.instance.list(widget.table);if(mounted)setState((){});}
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.title)),
    floatingActionButton:FloatingActionButton.extended(
      onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>GenericForm(table:widget.table,title:widget.title))).then((_)=>load()),
      icon:const Icon(Icons.add),label:const Text('Add record')),
    body:rows.isEmpty?empty('No records saved.'):ListView(
      children:rows.map((r)=>Card(child:ListTile(
        title:Text((r['name']??'Record').toString()),
        subtitle:Text(r.entries.where((e)=>e.key!='id').map((e)=>e.key+': '+e.value.toString()).take(3).join(' · ')),
      ))).toList(),
    ),
  );
}

class GenericForm extends StatefulWidget {
  final String table;final String title;
  const GenericForm({super.key,required this.table,required this.title});
  @override State<GenericForm> createState()=>_GenericFormState();
}
class _GenericFormState extends State<GenericForm>{
  final name=TextEditingController(),category=TextEditingController(),details=TextEditingController();
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text('Add '+widget.title)),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      TextField(controller:name,decoration:const InputDecoration(labelText:'Name')),
      TextField(controller:category,decoration:const InputDecoration(labelText:'Category / role')),
      TextField(controller:details,decoration:const InputDecoration(labelText:'Details / notes')),
      const SizedBox(height:12),
      FilledButton(onPressed:()async{
        if(name.text.trim().isEmpty)return;
        if(widget.table=='designs'){
          await ShopDb.instance.add('designs',{'name':name.text,'category':category.text,'details':details.text});
        }else{
          await ShopDb.instance.add('workers',{'name':name.text,'role':category.text,'rate':0});
        }
        if(mounted)Navigator.pop(context);
      },child:const Text('Save record')),
    ]),
  );
}

class Accounts extends StatefulWidget {
  const Accounts({super.key});
  @override State<Accounts> createState()=>_AccountsState();
}
class _AccountsState extends State<Accounts>{
  double paid=0,spent=0;
  Future<void> load()async{paid=await ShopDb.instance.sum('payments');spent=await ShopDb.instance.sum('expenses');if(mounted)setState((){});}
  @override void initState(){super.initState();load();}
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Payments and expenses')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      stat('Payments received','PKR '+fmt.format(paid),Icons.payments,Colors.green),
      const SizedBox(height:10),
      stat('Expenses','PKR '+fmt.format(spent),Icons.money_off,Colors.red),
      const SizedBox(height:10),
      stat('Cash movement','PKR '+fmt.format(paid-spent),Icons.analytics,navy),
      const SizedBox(height:16),
      FilledButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const MoneyForm(isPayment:true))).then((_)=>load()),child:const Text('Record payment')),
      OutlinedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const MoneyForm(isPayment:false))).then((_)=>load()),child:const Text('Record expense')),
    ]),
  );
}

class MoneyForm extends StatefulWidget{
  final bool isPayment;const MoneyForm({super.key,required this.isPayment});
  @override State<MoneyForm> createState()=>_MoneyFormState();
}
class _MoneyFormState extends State<MoneyForm>{
  final title=TextEditingController(),amount=TextEditingController();
  String category='Other',method='Cash';
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.isPayment?'Record payment':'Record expense')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      if(!widget.isPayment)TextField(controller:title,decoration:const InputDecoration(labelText:'Expense title')),
      TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Amount PKR')),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(initialValue:category,items:(widget.isPayment?['Payment','Advance','Final settlement','Other income']:['Rent','Electricity','Salaries','Fabric','Accessories','Transport','Repairs','Other']).map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>category=v!)),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(initialValue:method,items:['Cash','Bank','Easypaisa','JazzCash','Other'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>method=v!)),
      const SizedBox(height:12),
      FilledButton(onPressed:()async{
        final value=double.tryParse(amount.text);
        if(value==null||value<=0){await message(context,'Enter a valid amount.');return;}
        if(widget.isPayment){
          await ShopDb.instance.add('payments',{'amount':value,'method':method,'kind':category,'created':DateTime.now().toIso8601String()});
        }else{
          if(title.text.trim().isEmpty){await message(context,'Enter expense title.');return;}
          await ShopDb.instance.add('expenses',{'title':title.text,'category':category,'amount':value,'created':DateTime.now().toIso8601String()});
        }
        if(mounted)Navigator.pop(context);
      },child:const Text('Save')),
    ]),
  );
}

class Reports extends StatefulWidget{const Reports({super.key});@override State<Reports> createState()=>_ReportsState();}
class _ReportsState extends State<Reports>{
  int count=0,delivered=0;double value=0,balance=0,paid=0,spent=0;
  Future<void> load()async{
    final rows=await ShopDb.instance.list('orders');
    count=rows.length;delivered=rows.where((r)=>r['status']=='Delivered').length;
    value=rows.fold<double>(0,(a,r)=>a+(r['total'] as num).toDouble());
    balance=rows.fold<double>(0,(a,r)=>a+(r['balance'] as num).toDouble());
    paid=await ShopDb.instance.sum('payments');spent=await ShopDb.instance.sum('expenses');
    if(mounted)setState((){});
  }
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Reports')),body:ListView(padding:const EdgeInsets.all(16),children:[
    stat('Order value','PKR '+fmt.format(value),Icons.receipt,purple),
    const SizedBox(height:8),stat('Payments','PKR '+fmt.format(paid),Icons.payments,Colors.green),
    const SizedBox(height:8),stat('Outstanding','PKR '+fmt.format(balance),Icons.account_balance_wallet,Colors.orange),
    const SizedBox(height:8),stat('Expenses','PKR '+fmt.format(spent),Icons.money_off,Colors.red),
    const SizedBox(height:8),stat('Cash movement','PKR '+fmt.format(paid-spent),Icons.analytics,navy),
    ListTile(title:const Text('All orders'),trailing:Text(count.toString())),
    ListTile(title:const Text('Delivered'),trailing:Text(delivered.toString())),
    const Padding(padding:EdgeInsets.all(12),child:Text('Cash movement is not accounting profit; material cost and liabilities are not included.')),
  ]));
}

class Backup extends StatelessWidget{
  const Backup({super.key});
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Backup')),
    body:Padding(padding:const EdgeInsets.all(18),child:Column(children:[
      const Icon(Icons.backup,size:64,color:purple),
      const Text('Create a portable JSON backup of local shop data.'),
      const SizedBox(height:18),
      FilledButton.icon(onPressed:()async{
        final tables=['customers','orders','stock','measurements','payments','expenses','designs','workers','settings'];
        final data=<String,dynamic>{'app':'Tailor Master Pro','version':1,'tables':<String,dynamic>{}};
        for(final t in tables){data['tables'][t]=await ShopDb.instance.list(t);}
        final dir=await getApplicationDocumentsDirectory();
        final file=File(p.join(dir.path,'tailor_backup_'+DateFormat('yyyyMMdd_HHmm').format(DateTime.now())+'.json'));
        await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
        await Share.shareXFiles([XFile(file.path)],text:'Tailor Master Pro backup');
      },icon:const Icon(Icons.upload_file),label:const Text('Create and share backup')),
      const SizedBox(height:10),
      const Text('Restore/import is not enabled in this initial build. Store backups safely.'),
    ])),
  );
}

class ShopSettings extends StatefulWidget{const ShopSettings({super.key});@override State<ShopSettings> createState()=>_ShopSettingsState();}
class _ShopSettingsState extends State<ShopSettings>{
  final shop=TextEditingController(),phone=TextEditingController(),address=TextEditingController();
  Future<void> load()async{
    final rows=await ShopDb.instance.list('settings');
    final values={for(final row in rows)row['key']:row['value']};
    shop.text=(values['shop']??'Tailor Master Pro').toString();
    phone.text=(values['phone']??'').toString();
    address.text=(values['address']??'').toString();
  }
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Shop settings')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      TextField(controller:shop,decoration:const InputDecoration(labelText:'Shop name')),
      TextField(controller:phone,decoration:const InputDecoration(labelText:'Phone / WhatsApp')),
      TextField(controller:address,decoration:const InputDecoration(labelText:'Address')),
      const SizedBox(height:12),
      FilledButton(onPressed:()async{
        final values={'shop':shop.text,'phone':phone.text,'address':address.text};
        for(final entry in values.entries){await ShopDb.instance.db.insert('settings',{'key':entry.key,'value':entry.value},conflictAlgorithm:ConflictAlgorithm.replace);}
        if(mounted)await message(context,'Settings saved locally.');
      },child:const Text('Save settings')),
    ]),
  );
}
