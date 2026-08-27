
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const AttendanceApp());

class Student {
  final String id;
  final String name;
  Student(this.id, this.name);
}

class AttendanceRecord {
  final String id;
  final String name;
  final String date;
  final String time;

  AttendanceRecord(this.id, this.name, this.date, this.time);
}

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Attendance Scanner',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        fontFamily: 'sans',
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final Map<String, Student> students = {};
  final List<AttendanceRecord> attendance = [];
  String? selectedFile;
  String status = 'اختر ملف بيانات الطلاب (Excel) للبدء.';
  bool loading = false;

  @override
  void initState() {
    super.initState();
    _recoverBackup();
  }

  Future<void> _recoverBackup() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList('backup_attendance');
    if (raw == null || raw.isEmpty) return;
    if (!mounted) return;
    final recover = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('استرجاع جلسة سابقة'),
        content: Text('لقيت نسخة محفوظة من جلسة سابقة فيها ${raw.length} سجل حضور.\n\nعايز تكمل عليها؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('جلسة جديدة')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('استرجاع')),
        ],
      ),
    );
    if (recover == true) {
      setState(() {
        for (final line in raw) {
          final p = line.split('|');
          if (p.length == 4) attendance.add(AttendanceRecord(p[0], p[1], p[2], p[3]));
        }
        status = 'تم استرجاع الجلسة السابقة.';
      });
    } else {
      await prefs.remove('backup_attendance');
    }
  }

  Future<void> _pickExcel() async {
    setState(() => loading = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
        withData: true,
      );
      if (result == null) {
        setState(() => loading = false);
        return;
      }

      final f = result.files.single;
      Uint8List? bytes = f.bytes;
      if (bytes == null && f.path != null) bytes = await File(f.path!).readAsBytes();
      if (bytes == null) throw Exception('تعذر قراءة الملف.');

      final book = Excel.decodeBytes(bytes);
      if (book.tables.isEmpty) throw Exception('ملف Excel لا يحتوي على ورقة بيانات.');

      final sheet = book.tables.values.first;
      if (sheet.maxRows < 2) throw Exception('ملف Excel فارغ.');

      final headers = sheet.rows.first.map((c) => (c?.value ?? '').toString().trim()).toList();
      int idIndex = -1, nameIndex = -1;
      for (int i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase();
        if (h == 'id' || h == 'الكود' || h == 'code') idIndex = i;
        if (h == 'الاسم' || h == 'name') nameIndex = i;
      }
      if (idIndex < 0 || nameIndex < 0) {
        throw Exception('يجب أن يحتوي ملف Excel على عمودي ID/الكود والاسم.');
      }

      students.clear();
      for (int r = 1; r < sheet.rows.length; r++) {
        final row = sheet.rows[r];
        if (row.length <= idIndex) continue;
        var id = (row[idIndex]?.value ?? '').toString().trim();
        var name = row.length > nameIndex ? (row[nameIndex]?.value ?? '').toString().trim() : '';
        if (id.endsWith('.0')) id = id.substring(0, id.length - 2);
        if (id.isNotEmpty) students[id] = Student(id, name);
      }

      selectedFile = f.name;
      setState(() {
        loading = false;
        status = 'تم تحميل ${students.length} طالب. جاهز لمسح QR.';
      });
    } catch (e) {
      setState(() => loading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في ملف الطلاب: $e')),
        );
      }
    }
  }

  bool _alreadyToday(String id, String date) =>
      attendance.any((a) => a.id == id && a.date == date);

  Future<void> recordScan(String raw) async {
    final id = raw.trim();
    if (id.isEmpty) return;

    if (!students.containsKey(id)) {
      setState(() => status = '❌ الكود غير موجود | $id');
      return;
    }

    final now = DateTime.now();
    final date = DateFormat('yyyy-MM-dd').format(now);
    if (_alreadyToday(id, date)) {
      setState(() => status = '⚠️ مسجل بالفعل | ${students[id]!.name}');
      return;
    }

    final time = DateFormat('HH:mm:ss').format(now);
    attendance.add(AttendanceRecord(id, students[id]!.name, date, time));
    await _backup();
    setState(() => status = '✅ تم تسجيل الحضور | ${students[id]!.name} | $id');
  }

  Future<void> _backup() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'backup_attendance',
      attendance.map((a) => '${a.id}|${a.name}|${a.date}|${a.time}').toList(),
    );
  }

  Future<void> _clearSession() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('جلسة جديدة؟'),
        content: const Text('سيتم مسح الحضور الحالي من الجلسة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('بدء جلسة جديدة')),
        ],
      ),
    );
    if (ok == true) {
      attendance.clear();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('backup_attendance');
      setState(() => status = students.isEmpty ? 'اختر ملف بيانات الطلاب.' : 'جلسة جديدة جاهزة للمسح.');
    }
  }

  Future<void> _exportExcel() async {
    if (attendance.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا يوجد حضور مسجل للحفظ.')));
      return;
    }

    final controller = TextEditingController(
      text: 'attendance_${DateFormat('yyyy-MM-dd').format(DateTime.now())}',
    );

    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('حفظ ملف الحضور'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'اسم الملف بدون .xlsx'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (name == null) return;

    var fileName = name.isEmpty ? 'attendance_${DateFormat('yyyy-MM-dd').format(DateTime.now())}' : name;
    if (!fileName.toLowerCase().endsWith('.xlsx')) fileName += '.xlsx';

    final book = Excel.createExcel();
    final sheet = book[book.getDefaultSheet() ?? 'Sheet1'];
    sheet.appendRow([
      TextCellValue('ID'),
      TextCellValue('الاسم'),
      TextCellValue('التاريخ'),
      TextCellValue('وقت الحضور'),
    ]);
    for (final a in attendance) {
      sheet.appendRow([
        TextCellValue(a.id),
        TextCellValue(a.name),
        TextCellValue(a.date),
        TextCellValue(a.time),
      ]);
    }

    final encoded = book.encode();
    if (encoded == null) throw Exception('فشل إنشاء ملف Excel.');

    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/$fileName';
    await File(path).writeAsBytes(encoded, flush: true);

    await Share.shareXFiles([XFile(path)], text: 'ملف الحضور: $fileName');

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('backup_attendance');

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم إنشاء $fileName')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final todayCount = attendance.where((a) => a.date == today).length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Attendance Scanner'),
          actions: [
            IconButton(
              tooltip: 'جلسة جديدة',
              onPressed: _clearSession,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.table_chart, size: 30),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    selectedFile ?? 'لم يتم اختيار ملف الطلاب',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _pickExcel,
                                icon: const Icon(Icons.upload_file),
                                label: const Text('اختيار ملف Excel للطلاب'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: _statCard('الطلاب', '${students.length}', Icons.people)),
                        const SizedBox(width: 8),
                        Expanded(child: _statCard('حضور اليوم', '$todayCount', Icons.check_circle)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: const Text('الحالة'),
                        subtitle: Text(status),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: students.isEmpty
                          ? const Center(child: Text('اختَر ملف Excel ثم اضغط "فتح الكاميرا".'))
                          : ListView.builder(
                              itemCount: attendance.length,
                              itemBuilder: (_, i) {
                                final a = attendance[attendance.length - 1 - i];
                                return ListTile(
                                  leading: const CircleAvatar(child: Icon(Icons.check)),
                                  title: Text(a.name),
                                  subtitle: Text('${a.id}  •  ${a.time}'),
                                );
                              },
                            ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: students.isEmpty
                                ? null
                                : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => ScannerPage(onScan: recordScan),
                                      ),
                                    ),
                            icon: const Icon(Icons.qr_code_scanner),
                            label: const Text('فتح الكاميرا'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _exportExcel,
                            icon: const Icon(Icons.save_alt),
                            label: const Text('حفظ Excel'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _statCard(String title, String value, IconData icon) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Icon(icon),
              const SizedBox(height: 5),
              Text(title),
              Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      );
}

class ScannerPage extends StatefulWidget {
  final Future<void> Function(String) onScan;
  const ScannerPage({super.key, required this.onScan});

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  final MobileScannerController controller = MobileScannerController();
  String lastValue = '';
  DateTime lastScan = DateTime.fromMillisecondsSinceEpoch(0);
  String message = 'وجّه QR Code للكاميرا';

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _handle(String value) async {
    final now = DateTime.now();
    if (value == lastValue && now.difference(lastScan).inMilliseconds < 2000) return;
    lastValue = value;
    lastScan = now;
    await widget.onScan(value);
    if (mounted) setState(() => message = 'تمت معالجة: $value');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ماسح الحضور'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            onPressed: () => controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              for (final barcode in capture.barcodes) {
                final value = barcode.rawValue;
                if (value != null) {
                  _handle(value);
                  break;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                border: Border.all(width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 30,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .75),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 17),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
