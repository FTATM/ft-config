import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ftconfig/widgets/setup_widgets.dart';

import 'package:http/http.dart' as http;

// =====================================================
// TcpSetupPage — ตั้งค่า Modbus TCP Input เท่านั้น: host/port/unit id + register map
//
// การเลือก/ตั้งค่า Output ไม่อยู่ในหน้านี้อีกต่อไป — ย้ายไปที่:
//   - เปิด/ปิด output ตัวไหน: หน้า Dashboard (ผ่าน /api/mode)
//   - ตั้งค่ารายละเอียดของแต่ละ output (url/host/topic ฯลฯ): outputSetup.dart
// โครงเดียวกับ Rs485SetupPage ทุกอย่าง ต่างแค่ "การเชื่อมต่อ" เป็น Host/Port แทน serial pin/baud
//
// API paths:
//   GET/POST /api/input/tcp
//   GET/POST /api/input/tcp/registers
//   POST     /api/input/tcp/poll_now  ← ทดสอบอ่านค่า + ส่งออกไปยัง output ที่เปิดไว้ทันที
// =====================================================
class TcpSetupPage extends StatefulWidget {
  const TcpSetupPage({super.key, this.baseUrl = 'http://192.168.4.1'});

  final String baseUrl;

  @override
  State<TcpSetupPage> createState() => _TcpSetupPageState();
}

class _RegisterRow {
  _RegisterRow({
    required String label,
    required String address,
    String type = 'uint16',
    String scale = '1',
    bool swapWords = false,
  })  : labelController = TextEditingController(text: label),
        addressController = TextEditingController(text: address),
        scaleController = TextEditingController(text: scale),
        type = type,
        swapWords = swapWords;

  final TextEditingController labelController;
  final TextEditingController addressController;
  final TextEditingController scaleController;
  String type;
  bool swapWords;

  void dispose() {
    labelController.dispose();
    addressController.dispose();
    scaleController.dispose();
  }
}

class _TcpSetupPageState extends State<TcpSetupPage> {
  static const _timeout = Duration(seconds: 15);
  static const _dataTypes = ['uint16', 'int16', 'uint32', 'int32', 'float32'];

  // ── TCP connection config ─────────────────────────
  final _hostController = TextEditingController();
  final _portController = TextEditingController(text: '502');
  final _unitIdController = TextEditingController(text: '1');
  final _pollIntervalController = TextEditingController();
  int _functionCode = 3;
  bool _loadingConfig = true;
  bool _savingConfig = false;
  String? _configError;

  // ── Registers ─────────────────────────────────────
  final List<_RegisterRow> _registerRows = [];
  bool _loadingRegisters = true;
  bool _savingRegisters = false;
  String? _registersError;

  // ── Test ──────────────────────────────────────────
  bool _testing = false;
  String? _testResult;

  // ── Lifecycle ─────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _unitIdController.dispose();
    _pollIntervalController.dispose();
    for (final r in _registerRows) r.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([
      _loadConfig(),
      _loadRegisters(),
    ]);
  }

  void _showMessage(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  // =====================================================
  // API: /api/input/tcp  (host/port/unit id/function code)
  // =====================================================
  Future<void> _loadConfig() async {
    setState(() { _loadingConfig = true; _configError = null; });
    try {
      final res = await http
          .get(Uri.parse('${widget.baseUrl}/api/input/tcp'))
          .timeout(_timeout);
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        _hostController.text         = data['host']?.toString() ?? '';
        _portController.text         = '${data['port']              ?? 502}';
        _unitIdController.text       = '${data['unit_id']            ?? 1}';
        _pollIntervalController.text = '${data['poll_interval_ms']   ?? 5000}';
        setState(() {
          _functionCode = int.tryParse('${data['function_code'] ?? 3}') ?? 3;
          _loadingConfig = false;
        });
      } else {
        setState(() { _configError = 'โหลดค่าไม่สำเร็จ (${res.statusCode})'; _loadingConfig = false; });
      }
    } on TimeoutException {
      if (!mounted) return;
      setState(() { _configError = 'หมดเวลาเชื่อมต่อ'; _loadingConfig = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _configError = 'เกิดข้อผิดพลาด: $e'; _loadingConfig = false; });
    }
  }

  Future<void> _saveConfig() async {
    if (_hostController.text.trim().isEmpty) {
      _showMessage('กรุณากรอก Host ของอุปกรณ์ Modbus TCP');
      return;
    }
    setState(() => _savingConfig = true);
    final body = {
      "host":              _hostController.text.trim(),
      "port":              int.tryParse(_portController.text.trim())         ?? 502,
      "unit_id":           int.tryParse(_unitIdController.text.trim())       ?? 1,
      "function_code":     _functionCode,
      "poll_interval_ms":  int.tryParse(_pollIntervalController.text.trim()) ?? 5000,
    };
    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/api/input/tcp'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
      if (!mounted) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>?;
      _showMessage(res.statusCode == 200 && data?['success'] == true
          ? 'บันทึกการตั้งค่า Modbus TCP สำเร็จ'
          : (data?['message']?.toString() ?? 'บันทึกไม่สำเร็จ'));
    } on TimeoutException {
      if (!mounted) return;
      _showMessage('หมดเวลาเชื่อมต่อ');
    } catch (e) {
      if (!mounted) return;
      _showMessage('เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _savingConfig = false);
    }
  }

  // =====================================================
  // API: /api/input/tcp/registers
  // =====================================================
  Future<void> _loadRegisters() async {
    setState(() { _loadingRegisters = true; _registersError = null; });
    try {
      final res = await http
          .get(Uri.parse('${widget.baseUrl}/api/input/tcp/registers'))
          .timeout(_timeout);
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        for (final r in _registerRows) r.dispose();
        _registerRows.clear();
        data.forEach((label, value) {
          final v = value as Map<String, dynamic>;
          _registerRows.add(_RegisterRow(
            label:     label,
            address:   v['address']?.toString()  ?? '',
            type:      v['type']?.toString()     ?? 'uint16',
            scale:     '${v['scale']             ?? 1}',
            swapWords: v['swap_words'] == true,
          ));
        });
        setState(() => _loadingRegisters = false);
      } else {
        setState(() { _registersError = 'โหลด register ไม่สำเร็จ (${res.statusCode})'; _loadingRegisters = false; });
      }
    } on TimeoutException {
      if (!mounted) return;
      setState(() { _registersError = 'หมดเวลาเชื่อมต่อ'; _loadingRegisters = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _registersError = 'เกิดข้อผิดพลาด: $e'; _loadingRegisters = false; });
    }
  }

  Future<void> _saveRegisters() async {
    setState(() => _savingRegisters = true);
    final Map<String, dynamic> body = {};
    for (final row in _registerRows) {
      final label   = row.labelController.text.trim();
      final address = row.addressController.text.trim();
      if (label.isEmpty || address.isEmpty) continue;
      body[label] = {
        "address":    address,
        "type":       row.type,
        "scale":      double.tryParse(row.scaleController.text.trim()) ?? 1.0,
        "swap_words": row.swapWords,
      };
    }
    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/api/input/tcp/registers'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
      if (!mounted) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>?;
      _showMessage(res.statusCode == 200 && data?['success'] == true
          ? 'บันทึก Register สำเร็จ (${body.length} รายการ)'
          : (data?['message']?.toString() ?? 'บันทึกไม่สำเร็จ'));
    } on TimeoutException {
      if (!mounted) return;
      _showMessage('หมดเวลาเชื่อมต่อ');
    } catch (e) {
      if (!mounted) return;
      _showMessage('เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _savingRegisters = false);
    }
  }

  void _addRegisterRow() => setState(() => _registerRows.add(_RegisterRow(label: '', address: '')));
  void _removeRegisterRow(int index) => setState(() => _registerRows.removeAt(index).dispose());

  // =====================================================
  // API: POST /api/input/tcp/poll_now
  // =====================================================
  Future<void> _testPollNow() async {
    setState(() { _testing = true; _testResult = null; });
    try {
      final res = await http
          .post(Uri.parse('${widget.baseUrl}/api/input/tcp/poll_now'))
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>?;
        if (data?['success'] == true) {
          final results = (data?['results'] as Map<String, dynamic>?) ?? {};
          final summary = results.entries
              .map((e) => '${e.key}: ${e.value == true ? "สำเร็จ" : "ไม่สำเร็จ"}')
              .join(', ');
          setState(() {
            _testResult = 'อ่านได้ ${data?['fields_read'] ?? 0} field'
                '${summary.isNotEmpty ? " → $summary" : " (ไม่มี output เปิดอยู่ — ไปเปิดที่หน้า Dashboard)"}';
          });
        } else {
          setState(() => _testResult = data?['message']?.toString() ?? 'ทดสอบไม่สำเร็จ');
        }
      } else {
        setState(() => _testResult = 'ทดสอบไม่สำเร็จ (${res.statusCode})');
      }
    } on TimeoutException {
      if (!mounted) return;
      setState(() => _testResult = 'หมดเวลารอผลทดสอบ');
    } catch (e) {
      if (!mounted) return;
      setState(() => _testResult = 'เกิดข้อผิดพลาด: $e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  // =====================================================
  // Build
  // =====================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("ตั้งค่า Modbus TCP"),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _loadAll)],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildConnectionCard(),
            const SizedBox(height: 16),
            _buildRegistersCard(),
            const SizedBox(height: 16),
            _buildTestCard(),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // Card widgets
  // =====================================================

  Widget _buildConnectionCard() {
    if (_loadingConfig) {
      return const SetupSection(
        icon: Icons.lan,
        title: "การเชื่อมต่อ Modbus TCP",
        children: [Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_configError != null) InfoBox(_configError!, error: true),
        SetupSection(
          icon: Icons.lan,
          title: "ปลายทาง (Network)",
          subtitle: "อุปกรณ์ Modbus TCP ใน LAN เดียวกัน เช่น PLC / gateway",
          children: [
            FieldRow([
              TextField(controller: _hostController,
                  decoration: fieldDeco("Host / IP", hint: "192.168.1.100", icon: Icons.dns)),
              TextField(controller: _portController, keyboardType: TextInputType.number,
                  decoration: fieldDeco("Port", hint: "502")),
            ], flex: const [3, 2]),
          ],
        ),
        const SizedBox(height: 12),
        SetupSection(
          icon: Icons.schedule,
          title: "การอ่านค่า Modbus",
          subtitle: "Unit ID, Function Code และความถี่ในการอ่าน",
          children: [
            FieldRow([
              TextField(controller: _unitIdController, keyboardType: TextInputType.number,
                  decoration: fieldDeco("Unit ID")),
              DropdownButtonFormField<int>(
                initialValue: _functionCode,
                isExpanded: true,
                decoration: fieldDeco("Function Code"),
                items: const [
                  DropdownMenuItem(value: 3, child: Text("FC3 (Holding)")),
                  DropdownMenuItem(value: 4, child: Text("FC4 (Input)")),
                ],
                onChanged: (v) => setState(() => _functionCode = v ?? 3),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _pollIntervalController,
              keyboardType: TextInputType.number,
              decoration: fieldDeco("Poll Interval (ms)", helper: "ความถี่ในการอ่านค่า + ส่งข้อมูลอัตโนมัติ"),
            ),
            const SizedBox(height: 14),
            SaveButton(label: "บันทึกการตั้งค่า", saving: _savingConfig, onPressed: _saveConfig),
          ],
        ),
      ],
    );
  }

  Widget _buildRegistersCard() {
    return SetupSection(
      icon: Icons.table_rows,
      title: "Register Mapping",
      subtitle: "จับคู่ Address ของอุปกรณ์ ↔ ชื่อ Key (${_registerRows.length} รายการ)",
      children: [
        if (_loadingRegisters)
          const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
        else ...[
          if (_registersError != null) InfoBox(_registersError!, error: true),
          if (_registerRows.isEmpty)
            const InfoBox("ยังไม่มี register — กด \"เพิ่ม Register\" ด้านล่าง"),
          ..._registerRows.asMap().entries.map((e) => RegisterRowCard(
                index: e.key,
                label: e.value.labelController,
                address: e.value.addressController,
                scale: e.value.scaleController,
                type: e.value.type,
                types: _dataTypes,
                swap: e.value.swapWords,
                onType: (v) => setState(() => e.value.type = v),
                onSwap: (v) => setState(() => e.value.swapWords = v),
                onDelete: () => _removeRegisterRow(e.key),
              )),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _addRegisterRow,
              icon: const Icon(Icons.add),
              label: const Text("เพิ่ม Register"),
            ),
          ),
          const SizedBox(height: 10),
          SaveButton(label: "บันทึก Register ทั้งหมด", saving: _savingRegisters, onPressed: _saveRegisters),
        ],
      ],
    );
  }

  Widget _buildTestCard() {
    return SetupSection(
      icon: Icons.play_circle_outline,
      title: "ทดสอบ",
      subtitle: "อ่านค่าจาก Modbus TCP ทันที แล้วส่งไป Output ที่เปิดอยู่ (ไม่ต้องรอ interval)",
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _testing ? null : _testPollNow,
            icon: _testing
                ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow),
            label: Text(_testing ? "กำลังทดสอบ..." : "ทดสอบอ่านค่าตอนนี้"),
          ),
        ),
        if (_testResult != null) ...[
          const SizedBox(height: 12),
          InfoBox(_testResult!),
        ],
      ],
    );
  }
}
