import 'dart:io';
import 'package:flutter/material.dart';

void main() => runApp(const PraxisApp());

class PraxisApp extends StatelessWidget {
  const PraxisApp({super.key});
  @override Widget build(BuildContext context) => const MaterialApp(debugShowCheckedModeBanner: false, home: CleanerPage());
}

class CleanerPage extends StatefulWidget { const CleanerPage({super.key}); @override State<CleanerPage> createState() => _CleanerPageState(); }
class _CleanerPageState extends State<CleanerPage> {
  final service = SafeCleaner(); int free = 0, reclaim = 0; bool busy = true; String status = 'Scanning safe cleanup targets…';
  @override void initState() { super.initState(); scan(); }
  Future<void> scan() async { setState(() { busy = true; status = 'Scanning safe cleanup targets…'; }); final r = await service.scan(); if (mounted) setState(() { free = r.$1; reclaim = r.$2; status = r.$3; busy = false; }); }
  Future<void> clean() async { final yes = await showDialog<bool>(context: context, builder: (_) => AlertDialog(title: const Text('Run safe cleanup?'), content: const Text('Only selected caches are removed. Android SDK, ADB, Flutter, Gradle, .android, and project folders are protected.'), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clean safely'))])); if (yes != true) return; setState(() { busy = true; status = 'Cleaning selected caches…'; }); final r = await service.clean(); if (mounted) setState(() { free = r.$1; reclaim = r.$2; status = r.$3; busy = false; }); }
  @override Widget build(BuildContext context) => Scaffold(backgroundColor: const Color(0xFF062B35), body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Row(children: [ClipRRect(borderRadius: BorderRadius.circular(22),child: Image.asset('assets/praxis_logo.png',width: 70,height: 70,fit: BoxFit.cover)), const SizedBox(width: 16), const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [Text('Praxis Cleaner',style: TextStyle(color: Colors.white,fontSize: 30,fontWeight: FontWeight.w800)),Text('Safe storage management for macOS and Windows',style: TextStyle(color: Color(0xFFB8D3D4)))])), const Chip(label: Text('PROTECTED MODE'))]), const SizedBox(height: 22),
    Row(children: [_card('Available storage',bytes(free),Icons.storage,Colors.white),const SizedBox(width: 16),_card('Safe to reclaim',bytes(reclaim),Icons.auto_awesome,const Color(0xFF42E8D1))]), const SizedBox(height: 16),
    Container(width: double.infinity,padding: const EdgeInsets.all(22),decoration: BoxDecoration(color: const Color(0xFF0B3A45),borderRadius: BorderRadius.circular(20)),child: const Column(crossAxisAlignment: CrossAxisAlignment.start,children: [Text('Always protected',style: TextStyle(color: Colors.white,fontWeight: FontWeight.bold,fontSize: 18)),SizedBox(height: 10),Text('Android SDK, ADB/platform-tools, Flutter, Gradle, .android, and project folders are never selected for cleanup.',style: TextStyle(color: Color(0xFFD7EAEB),height: 1.4)),SizedBox(height: 8),Text('Cleanup is limited to selected Xcode files and application caches.',style: TextStyle(color: Color(0xFF42E8D1)))])), const SizedBox(height: 20),
    Row(children: [Expanded(child: Text(status,style: const TextStyle(color: Color(0xFFB8D3D4)))),OutlinedButton.icon(onPressed: busy?null:scan,icon: const Icon(Icons.refresh),label: const Text('Scan again')),const SizedBox(width: 10),FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0FC5A9),foregroundColor: const Color(0xFF062B35)),onPressed: busy?null:clean,icon: const Icon(Icons.cleaning_services),label: const Text('Run safe cleanup'))]), if(busy) const Padding(padding: EdgeInsets.only(top: 16),child: LinearProgressIndicator())
  ])))));
  Widget _card(String title,String value,IconData icon,Color color)=>Expanded(child: Container(padding: const EdgeInsets.all(20),decoration: BoxDecoration(color: const Color(0xFF0B3A45),borderRadius: BorderRadius.circular(20)),child: Column(crossAxisAlignment: CrossAxisAlignment.start,children:[Icon(icon,color: color,size: 28),const SizedBox(height: 13),Text(title,style: const TextStyle(color: Color(0xFFB8D3D4))),Text(value,style: const TextStyle(color: Colors.white,fontSize: 29,fontWeight: FontWeight.bold))])));
}

class SafeCleaner {
  List<Directory> get targets { final e=Platform.environment; if(Platform.isMacOS){final h=e['HOME']!; return ['Library/Developer/Xcode/iOS DeviceSupport','Library/Developer/Xcode/DerivedData','Library/Caches/Google','Library/Caches/com.spotify.client','Library/Caches/BraveSoftware','Library/Caches/com.openai.codex','Library/Caches/com.microsoft.VSCode.ShipIt','Library/Caches/Comet','Library/Caches/com.operasoftware.OperaGX'].map((p)=>Directory('$h/$p')).toList();} final l=e['LOCALAPPDATA']??''; return ['Google/Chrome/User Data/Default/Cache','Microsoft/Edge/User Data/Default/Cache','Spotify/Storage','Code/Cache','CrashDumps'].map((p)=>Directory('$l\\$p')).toList(); }
  Future<(int,int,String)> scan() async { final r=targets.fold(0,(sum,d)=>sum+size(d)); return (await free(),r,r>0?'Safe cleanup targets found':'No selected cleanup targets found'); }
  Future<(int,int,String)> clean() async { for(final d in targets){try{if(d.existsSync())await d.delete(recursive:true);}catch(_){}} return (await free(),0,'Cleanup complete — protected development folders were untouched'); }
  int size(Directory d){var n=0;if(!d.existsSync())return n;try{for(final x in d.listSync(recursive:true,followLinks:false)){if(x is File)n+=x.lengthSync();}}catch(_){}return n;}
  Future<int> free() async {try{final r=await Process.run(Platform.isWindows?'powershell':'df',Platform.isWindows?['-NoProfile','-Command','(Get-PSDrive -Name C).Free']:['-k','/']);final n=RegExp(r'\d+').allMatches(r.stdout.toString()).map((x)=>int.parse(x.group(0)!)).toList();return Platform.isWindows?(n.isEmpty?0:n.last):(n.length<2?0:n[n.length-2]*1024);}catch(_){return 0;}}
}
String bytes(int n)=>n>=1073741824?'${(n/1073741824).toStringAsFixed(1)} GB':n>=1048576?'${(n/1048576).toStringAsFixed(1)} MB':'$n B';
