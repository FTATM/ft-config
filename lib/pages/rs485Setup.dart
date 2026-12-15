import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ftconfig/widgets/gpio.dart';
import 'package:ftconfig/widgets/setup_widgets.dart';

import 'package:http/http.dart' as http;

// =====================================================
// Rs485SetupPage — ตั้งค่า RS485 (Modbus RTU) Input เท่านั้น: serial connection + register map
//
// การเลือก/ตั้งค่า Output ไม่อยู่ในหน้านี้อีกต่อไป — ย้ายไปที่:
//   - เปิด/ปิด output ตัวไหน: หน้า Dashboard (ผ่าน /api/mode)
//   - ตั้งค่ารายละเอียดของแต่ละ output (url/host/topic ฯลฯ): outputSetup.dart
// เหตุผล: output เป็นอิสระจาก input โดยสิ้นเชิง (เปิดพร้อมกันได้หลายตัว ไม่ผูกกับ input
// ตัวไหน) การแปะ output card ซ้ำไว้ในทุกหน้า input จะต้องคอยแก้พร้อมกันหลายที่ทุกครั้ง
// ที่มีการเพิ่ม/แก้ output type ใหม่ — แยกออกมาเป็นหน้าเดียวใช้ร่วมกันดีกว่า
//
// API paths:
//   GET/POST /api/input/rs485
//   GET/POST /api/input/rs485/registers
//   POST     /api/input/rs485/poll_now  ← ทดสอบอ่านค่า + ส่งออกไปยัง output ที่เปิดไว้ทันที
// =====================================================
class Rs485SetupPage extends StatefulWidget {
  const Rs485SetupPage({super.key, this.baseUrl = 'http://192.168.4.1'});

  final String baseUrl;

  @override
  State<Rs485SetupPage> createState() => _Rs485SetupPageState();
}

class _RegisterRow {
  _RegisterRow({
    required String label,
    required String address,
    String type = 'uint16',
    String scale = '1',
    bool swapWords = false,
    this.readFc = 0,
    this.writeFc = 0,
    String writeAddress = '',
  })  : labelController = TextEditingController(text: label),
        addressController = TextEditingController(text: address),
        scaleController = TextEditingController(text: scale),
        type = type,
        swapWords = swapWords,
        writeAddressController = TextEditingController(text: writeAddress);

  final TextEditingController labelController;
  final TextEditingController addressController;
  final TextEditingController scaleController;
  final TextEditingController writeAddressController;
  String type;
  bool swapWords;
  int readFc;   // 0 = ใช้ FC รวมของ Input, 1 = Coils, 2 = Discrete Inputs, 3/4 = Holding/Input
  int writeFc;  // 0 = ไม่อนุญาตให้เขียน, 5 = Write Coil, 6 = Write Holding Register

  void dispose() {
    writeAddressController.dispose();
    labelController.dispose();
    addressController.dispose();
    scaleController.dispose();
  }
}

class _Rs485SetupPageState extends State<Rs485SetupPage> {
  static const _timeout = Duration(seconds: 5);
  static const _dataTypes = ['uint16', 'int16', 'uint32', 'int32', 'float32'];

  // ── Serial config ─────────────────────────────────
  final _rxPinController = TextEditingController();
  final _txPinController = TextEditingController();
  final _dePinController = TextEditingController();
  final _rePinController = TextEditingController();
  final _baudController = TextEditingController();
  final _slaveIdController = TextEditingController();
  final _pollIntervalController = TextEditingController();
  String _parity = 'N';
  int _stopBits = 1;
  int _dataBits = 8;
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
    _rxPinController.dispose();
    _txPinController.dispose();
    _dePinController.dispose();
    _rePinController.dispose();
    _baudController.dispose();
    _slaveIdController.dispose();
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
  // API: /api/input/rs485  (serial config)
  // =====================================================
  Future<void> _loadConfig() async {
    setState(() { _loadingConfig = true; _configError = null; });
    try {
      final res = await http
          .get(Uri.parse('${widget.baseUrl}/api/input/rs485'))
          .timeout(_timeout);
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        _rxPinController.text        = '${data['rx_pin']        ?? 16}';
        _txPinController.text        = '${data['tx_pin']        ?? 17}';
        _dePinController.text        = '${data['de_pin']        ?? -1}';
        _rePinController.text        = '${data['re_pin']        ?? -1}';
        _baudController.text         = '${data['baud']          ?? 9600}';
        _slaveIdController.text      = '${data['slave_id']      ?? 1}';
        _pollIntervalController.text = '${data['poll_interval_ms'] ?? 5000}';
        setState(() {
          _parity       = (data['parity']?.toString().isNotEmpty ?? false) ? data['parity'].toString() : 'N';
          _stopBits     = int.tryParse('${data['stop_bits']     ?? 1}') ?? 1;
          _dataBits     = 8; // firmware รองรับ 8 บิตเท่านั้น (buildSerialConfig)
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
    final pinError = gpioError('RX Pin', _rxPinController.text) ??
        gpioError('TX Pin', _txPinController.text, output: true) ??
        gpioError('DE Pin', _dePinController.text, output: true, allowUnused: true) ??
        gpioError('RE Pin', _rePinController.text, output: true, allowUnused: true);
    if (pinError != null) {
      _showMessage(pinError);
      return;
    }

    setState(() => _savingConfig = true);
    final body = {
      "rx_pin":          int.tryParse(_rxPinController.text.trim())        ?? 16,
      "tx_pin":          int.tryParse(_txPinController.text.trim())        ?? 17,
      "de_pin":          int.tryParse(_dePinController.text.trim())        ?? -1,
      "re_pin":          int.tryParse(_rePinController.text.trim())        ?? -1,
      "baud":            int.tryParse(_baudController.text.trim())         ?? 9600,
      "parity":          _parity,
      "stop_bits":       _stopBits,
      "data_bits":       _dataBits,
      "slave_id":        int.tryParse(_slaveIdController.text.trim())      ?? 1,
      "function_code":   _functionCode,
      "poll_interval_ms": int.tryParse(_pollIntervalController.text.trim()) ?? 5000,
    };
    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/api/input/rs485'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
      if (!mounted) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>?;
      _showMessage(res.statusCode == 200 && data?['success'] == true
          ? 'บันทึกการตั้งค่า RS485 สำเร็จ'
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
  // API: /api/input/rs485/registers
  // =====================================================
  Future<void> _loadRegisters() async {
    setState(() { _loadingRegisters = true; _registersError = null; });
    try {
      final res = await http
          .get(Uri.parse('${widget.baseUrl}/api/input/rs485/registers'))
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
            readFc:    (v['read_fc'] as num?)?.toInt() ?? 0,
            writeFc:   (v['write_fc'] as num?)?.toInt() ?? 0,
            writeAddress: (v['write_address'] is num && (v['write_address'] as num) >= 0)
                ? '${(v['write_address'] as num).toInt()}'
                : '',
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
        "read_fc":    row.readFc,
        "write_fc":   row.writeFc,
        "write_address": int.tryParse(row.writeAddressController.text.trim()) ?? -1,
      };
    }
    try {
      final res = await http
          .post(
            Uri.parse('${widget.baseUrl}/api/input/rs485/registers'),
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
  // API: POST /api/input/rs485/poll_now
  // =====================================================
  Future<void> _testPollNow() async {
    setState(() { _testing = true; _testResult = null; });
    try {
      final res = await http
          .post(Uri.parse('${widget.baseUrl}/api/input/rs485/poll_now'))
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
        title: const Text("ตั้งค่า RS485 / Modbus"),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _loadAll)],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildSerialConfigCard(),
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

  Widget _buildSerialConfigCard() {
    if (_loadingConfig) {
      return const SetupSection(
        icon: Icons.settings_input_component,
        title: "การเชื่อมต่อ RS485",
        children: [Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_configError != null) InfoBox(_configError!, error: true),
        SetupSection(
          icon: Icons.settings_input_component,
          title: "ขาสัญญาณ (Pins)",
          subtitle: "กำหนดขา GPIO ที่ต่อกับโมดูล RS485",
          children: [
            FieldRow([
              TextField(controller: _rxPinController, keyboardType: TextInputType.number, decoration: fieldDeco("RX Pin")),
              TextField(controller: _txPinController, keyboardType: TextInputType.number, decoration: fieldDeco("TX Pin")),
            ]),
            const SizedBox(height: 12),
            FieldRow([
              TextField(controller: _dePinController, keyboardType: TextInputType.number,
                  decoration: fieldDeco("DE Pin", helper: "-1 ถ้าไม่ใช้")),
              TextField(controller: _rePinController, keyboardType: TextInputType.number,
                  decoration: fieldDeco("RE Pin", helper: "ถ้าแยกขา RE")),
            ]),
          ],
        ),
        const SizedBox(height: 12),
        SetupSection(
          icon: Icons.speed,
          title: "พารามิเตอร์พอร์ตอนุกรม",
          subtitle: "ต้องตรงกับอุปกรณ์ปลายทาง",
          children: [
            TextField(controller: _baudController, keyboardType: TextInputType.number, decoration: fieldDeco("Baud Rate")),
            const SizedBox(height: 12),
            FieldRow([
              DropdownButtonFormField<int>(
                initialValue: _dataBits,
                isExpanded: true,
                decoration: fieldDeco("Data Bits"),
                items: const [DropdownMenuItem(value: 8, child: Text("8"))],
                onChanged: (v) => setState(() => _dataBits = v ?? 8),
              ),
              DropdownButtonFormField<String>(
                initialValue: _parity,
                isExpanded: true,
                decoration: fieldDeco("Parity"),
                items: const [
                  DropdownMenuItem(value: 'N', child: Text("None")),
                  DropdownMenuItem(value: 'E', child: Text("Even")),
                  DropdownMenuItem(value: 'O', child: Text("Odd")),
                ],
                onChanged: (v) => setState(() => _parity = v ?? 'N'),
              ),
              DropdownButtonFormField<int>(
                initialValue: _stopBits,
                isExpanded: true,
                decoration: fieldDeco("Stop"),
                items: const [DropdownMenuItem(value: 1, child: Text("1")), DropdownMenuItem(value: 2, child: Text("2"))],
                onChanged: (v) => setState(() => _stopBits = v ?? 1),
              ),
            ]),
            const Padding(
              padding: EdgeInsets.only(top: 4, left: 4),
              child: Text("Data Bits: firmware รองรับ 8 บิต", style: TextStyle(fontSize: 12, color: Colors.grey)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SetupSection(
          icon: Icons.schedule,
          title: "การอ่านค่า Modbus",
          subtitle: "Slave, Function Code และความถี่ในการอ่าน",
          children: [
            FieldRow([
              TextField(controller: _slaveIdController, keyboardType: TextInputType.number, decoration: fieldDeco("Slave ID")),
              DropdownButtonFormField<int>(
                initialValue: _functionCode,
                isExpanded: true,
                decoration: fieldDeco("Function Code"),
                items: const [
                  DropdownMenuItem(value: 1, child: Text("FC1 (Coils / Relay)")),
                  DropdownMenuItem(value: 2, child: Text("FC2 (Discrete Input)")),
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

  // ตั้ง FC อ่าน/เขียนรายตัว — เช่น relay: อ่าน FC1 (Coils), เขียน FC5 (Write Coil)
  Widget _buildFcRow(_RegisterRow row) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('การอ่าน / เขียน (Function Code)',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        FieldRow([
          DropdownButtonFormField<int>(
            initialValue: row.readFc,
            isExpanded: true,
            decoration: fieldDeco('Read FC'),
            items: const [
              DropdownMenuItem(value: 0, child: Text("ตามค่าด้านบน")),
              DropdownMenuItem(value: 1, child: Text("FC1 Coils")),
              DropdownMenuItem(value: 2, child: Text("FC2 Discrete")),
              DropdownMenuItem(value: 3, child: Text("FC3 Holding")),
              DropdownMenuItem(value: 4, child: Text("FC4 Input")),
            ],
            onChanged: (v) => setState(() => row.readFc = v ?? 0),
          ),
          DropdownButtonFormField<int>(
            initialValue: row.writeFc,
            isExpanded: true,
            decoration: fieldDeco('Write FC'),
            items: const [
              DropdownMenuItem(value: 0, child: Text("ไม่อนุญาต")),
              DropdownMenuItem(value: 5, child: Text("FC5 Coil")),
              DropdownMenuItem(value: 6, child: Text("FC6 Holding")),
            ],
            onChanged: (v) => setState(() => row.writeFc = v ?? 0),
          ),
        ]),
        if (row.writeFc != 0) ...[
          const SizedBox(height: 10),
          TextField(
            controller: row.writeAddressController,
            keyboardType: TextInputType.number,
            decoration: fieldDeco('Write Address', hint: 'เว้นว่าง = ใช้ Address เดียวกับที่อ่าน'),
          ),
        ],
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
                extra: _buildFcRow(e.value),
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
      subtitle: "อ่านค่าจาก Modbus ทันที แล้วส่งไป Output ที่เปิดอยู่ (ไม่ต้องรอ interval)",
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
