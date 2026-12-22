import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MaterialApp(home: Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final roll = TextEditingController();
  final server = TextEditingController();
  String status = 'Enter your details and press Start';
  bool running = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      roll.text = p.getString('roll') ?? '';
      server.text = p.getString('server') ?? '';
    });
  }

  void show(String s) {
    if (mounted) setState(() => status = s);
  }

  Future<String?> findCode() async {
    final found = Completer<String?>();
    final sub = FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        final data = r.advertisementData.manufacturerData[0xFFFF];
        if (data != null && data.length == 8 && !found.isCompleted) {
          found.complete(data.map((b) => b.toRadixString(16).padLeft(2, '0')).join());
        }
      }
    });
    try {
      await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 10), androidUsesFineLocation: true);
      return await found.future
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
    } finally {
      await FlutterBluePlus.stopScan();
      await sub.cancel();
    }
  }

  Future<void> start() async {
    if (running || roll.text.trim().isEmpty || server.text.trim().isEmpty) return;
    setState(() => running = true);
    await [Permission.bluetoothScan, Permission.bluetoothConnect, Permission.location].request();
    final p = await SharedPreferences.getInstance();
    await p.setString('roll', roll.text.trim());
    await p.setString('server', server.text.trim());
    var device = p.getString('device');
    if (device == null) {
      device = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
      await p.setString('device', device);
    }
    var done = false;
    while (!done && mounted) {
      try {
        show('Looking for classroom...');
        final code = await findCode();
        if (code == null) {
          show('Classroom not found. Turn on Bluetooth and Location.');
        } else {
          final res = await http.post(
              Uri.parse('http://${server.text.trim()}:5000/mark'),
              body: {'student': roll.text, 'device': device, 'code': code}
          ).timeout(const Duration(seconds: 8));
          show(res.body);
          done = res.statusCode == 200;
        }
      } catch (e) {
        show('Error: $e');
      }
      if (!done) await Future.delayed(const Duration(seconds: 10));
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Attendance')),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          TextField(controller: roll, decoration: const InputDecoration(labelText: 'Roll number')),
          TextField(controller: server, decoration: const InputDecoration(labelText: 'Server address')),
          const SizedBox(height: 24),
          FilledButton(onPressed: running ? null : start, child: const Text('Start')),
          const SizedBox(height: 24),
          Text(status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
        ]),
      );
}
