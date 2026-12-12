import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ftconfig/theme.dart';
import 'package:ftconfig/pages/canSetup.dart';
import 'package:ftconfig/pages/ioSetup.dart';
import 'package:ftconfig/pages/outputSetup.dart';
import 'package:ftconfig/pages/rs485Setup.dart';
import 'package:ftconfig/pages/tcpSetup.dart';
import 'package:http/http.dart' as http;

// =====================================================
// ชั้น "โหมดการทำงาน" ตาม TOR — แปลงเป็นคู่ input/outputs ของ /api/mode เดิม
// (ไม่ต้องแก้ firmware)
//
//   Config Gateway   : input Modbus rs485|tcp → output api และ/หรือ mqtt
//   Converter Module : 6 ทิศทาง (ตาราง _kConverters)
//   I/O (GPIO)       : input เลือก GPIO | Modbus TCP | Modbus RS485
//                      output เลือก GPIO | Modbus TCP | Modbus RS485
//                      (ต้องมี GPIO อย่างน้อย 1 ฝั่ง — ไม่งั้นเป็น Converter/Gateway)
//
// หมายเหตุ: "TCP/IP" ในโหมด Converter หมายถึง Modbus TCP
//   - เป็น input  → /api/input/tcp   (input = "tcp")
//   - เป็น output → /api/output/modbus_tcp (output = "modbus_tcp")
// =====================================================

enum OpMode { gateway, converter, io, custom }

class _Converter {
  const _Converter(this.label, this.input, this.output);
  final String label;
  final String input;
  final String output;
}

const List<_Converter> _kConverters = [
  _Converter('TCP/IP To Modbus', 'tcp', 'rs485'),
  _Converter('TCP/IP To Can bus', 'tcp', 'can'),
  _Converter('Modbus To TCP/IP', 'rs485', 'modbus_tcp'),
  _Converter('Modbus To Can bus', 'rs485', 'can'),
  _Converter('Can bus To TCP/IP', 'can', 'modbus_tcp'),
  _Converter('Can bus To Modbus', 'can', 'rs485'),
];

// โหมด I/O: ชนิดที่เลือกได้ของ input / output (ชื่อตาม /api/mode)
const _kIoIn = ['io', 'tcp', 'rs485'];
const _kIoOut = ['io', 'modbus_tcp', 'rs485'];
const Map<String, String> _kIoLabels = {
  'io': 'GPIO',
  'tcp': 'Modbus TCP/IP',
  'modbus_tcp': 'Modbus TCP/IP',
  'rs485': 'Modbus RS485',
};

const _timeout = Duration(seconds: 15);

/// เดาโหมดจาก input/outputs ที่ device ตั้งอยู่ — คืน (โหมด, index ของ converter ถ้ามี)
({OpMode mode, int converterIndex}) detectMode(String input, Set<String> allOutputs) {
  // 'app' เป็น output ที่แอปเปิดไว้เสมอเพื่อดูค่า Input สด ๆ ไม่นับเป็นส่วนของโหมด
  final outputs = allOutputs.where((o) => o != 'app').toSet();
  for (var i = 0; i < _kConverters.length; i++) {
    final c = _kConverters[i];
    if (c.input == input && outputs.length == 1 && outputs.contains(c.output)) {
      return (mode: OpMode.converter, converterIndex: i);
    }
  }
  if (outputs.length == 1 &&
      _kIoIn.contains(input) &&
      _kIoOut.contains(outputs.first) &&
      (input == 'io' || outputs.first == 'io')) {
    return (mode: OpMode.io, converterIndex: -1);
  }
  if ((input == 'rs485' || input == 'tcp') &&
      outputs.isNotEmpty &&
      outputs.every((o) => o == 'api' || o == 'mqtt')) {
    return (mode: OpMode.gateway, converterIndex: -1);
  }
  return (mode: OpMode.custom, converterIndex: -1);
}

String modeTitle(OpMode m) {
  switch (m) {
    case OpMode.gateway:
      return 'Config Gateway';
    case OpMode.converter:
      return 'Converter Module';
    case OpMode.io:
      return 'I/O (GPIO)';
    case OpMode.custom:
      return 'กำหนดเอง (Advanced)';
  }
}

Future<({String input, Set<String> outputs})> _fetchMode(String baseUrl) async {
  final res = await http.get(Uri.parse('$baseUrl/api/mode')).timeout(_timeout);
  if (res.statusCode != 200) throw Exception('โหลดค่าไม่สำเร็จ (${res.statusCode})');
  final data = jsonDecode(res.body) as Map<String, dynamic>;
  final outputs = (data['outputs'] as List<dynamic>? ?? []).map((e) => e.toString()).toSet();
  return (input: data['input']?.toString() ?? 'rs485', outputs: outputs);
}

/// คืนข้อความ error หรือ null ถ้าสำเร็จ
Future<String?> _postMode(String baseUrl, String input, Set<String> outputs) async {
  try {
    final res = await http
        .post(
          Uri.parse('$baseUrl/api/mode'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'input': input, 'outputs': outputs.toList()}),
        )
        .timeout(_timeout);
    final data = jsonDecode(res.body) as Map<String, dynamic>?;
    if (res.statusCode == 200 && data?['success'] == true) return null;
    return data?['message']?.toString() ?? 'บันทึกไม่สำเร็จ (${res.statusCode})';
  } on TimeoutException {
    return 'หมดเวลาเชื่อมต่อ';
  } catch (e) {
    return 'เกิดข้อผิดพลาด: $e';
  }
}

// =====================================================
// หน้าเลือกโหมด (3 การ์ด)
// =====================================================
class ModeSelectPage extends StatefulWidget {
  const ModeSelectPage({super.key, required this.baseUrl, this.isAp = false});
  final String baseUrl;
  // อุปกรณ์อยู่โหมด AP (ยังไม่ต่อ Wi-Fi) — แสดงคำเตือนเท่านั้น ไม่บล็อกการเลือก
  final bool isAp;

  @override
  State<ModeSelectPage> createState() => _ModeSelectPageState();
}

class _ModeSelectPageState extends State<ModeSelectPage> {
  bool _loading = true;
  String? _error;
  String _input = 'rs485';
  Set<String> _outputs = {'api'};
  OpMode _current = OpMode.custom;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final m = await _fetchMode(widget.baseUrl);
      if (!mounted) return;
      setState(() {
        _input = m.input;
        _outputs = m.outputs;
        _current = detectMode(m.input, m.outputs).mode;
        _loading = false;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _error = 'หมดเวลาเชื่อมต่อ';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _open(OpMode mode) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ModeDetailPage(
          baseUrl: widget.baseUrl,
          mode: mode,
          input: _input,
          outputs: _outputs,
          isAp: widget.isAp,
        ),
      ),
    );
    if (mounted) _load();
  }

  Widget _card(OpMode mode, IconData icon, String subtitle) {
    final active = _current == mode;
    return Card(
      elevation: active ? 4 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: active ? kBrandOrange : Colors.transparent, width: 2),
      ),
      child: ListTile(
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(modeTitle(mode), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: active ? const Chip(label: Text('ใช้งานอยู่')) : const Icon(Icons.chevron_right),
        onTap: () => _open(mode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('เลือกโหมดการทำงาน'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ...[
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 8),
                ],
                if (widget.isAp) const _ApWarning(),
                if (_current == OpMode.custom)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'ค่าปัจจุบันไม่ตรงกับโหมดใดเลย (ตั้งผ่าน Advanced) — เลือกโหมดด้านล่างเพื่อตั้งใหม่',
                      style: TextStyle(color: Colors.orange),
                    ),
                  ),
                _card(OpMode.gateway, Icons.cloud_upload, 'Modbus TCP/IP หรือ RS485 → API / MQTT\nจับคู่ Register ↔ Key'),
                const SizedBox(height: 8),
                _card(OpMode.converter, Icons.swap_horiz, 'แปลงโปรโตคอล TCP/IP, Modbus, CAN bus (6 รูปแบบ)'),
                const SizedBox(height: 8),
                _card(OpMode.io, Icons.toggle_on, 'Input/Output เลือก GPIO, Modbus TCP/IP หรือ Modbus RS485'),
              ],
            ),
    );
  }
}

// =====================================================
// หน้ารายละเอียดของแต่ละโหมด
// =====================================================
class ModeDetailPage extends StatefulWidget {
  const ModeDetailPage({
    super.key,
    required this.baseUrl,
    required this.mode,
    required this.input,
    required this.outputs,
    this.isAp = false,
  });

  final bool isAp;
  final String baseUrl;
  final OpMode mode;
  final String input;
  final Set<String> outputs;

  @override
  State<ModeDetailPage> createState() => _ModeDetailPageState();
}

class _ModeDetailPageState extends State<ModeDetailPage> {
  // gateway: 'rs485' | 'tcp'
  late String _link;
  // gateway: output ที่เลือก (api / mqtt)
  final Set<String> _gwOutputs = {'api'};
  int _converter = 0;
  // io mode: ชนิด input / output
  String _ioIn = 'io';
  String _ioOut = 'io';
  bool _saving = false;
  bool _applied = false; // เคย apply แล้ว → ปุ่ม config ใช้งานได้

  @override
  void initState() {
    super.initState();
    final detected = detectMode(widget.input, widget.outputs);
    // ถ้าอุปกรณ์อยู่ในโหมดนี้อยู่แล้ว ให้เริ่มจากค่าปัจจุบัน และเปิดปุ่ม config ได้เลย
    _applied = detected.mode == widget.mode;
    switch (widget.mode) {
      case OpMode.gateway:
        _link = widget.input == 'tcp' ? 'tcp' : 'rs485';
        final cur = widget.outputs.where((o) => o == 'api' || o == 'mqtt');
        if (detected.mode == OpMode.gateway && cur.isNotEmpty) {
          _gwOutputs
            ..clear()
            ..addAll(cur);
        }
        break;
      default:
        _link = 'rs485';
    }
    if (widget.mode == OpMode.io && detected.mode == OpMode.io) {
      _ioIn = widget.input;
      _ioOut = widget.outputs.firstWhere((o) => o != 'app');
    }
    if (detected.mode == OpMode.converter && widget.mode == OpMode.converter) {
      _converter = detected.converterIndex;
    }
  }

  String get _targetInput {
    switch (widget.mode) {
      case OpMode.gateway:
        return _link;
      case OpMode.converter:
        return _kConverters[_converter].input;
      case OpMode.io:
        return _ioIn;
      case OpMode.custom:
        return widget.input;
    }
  }

  Set<String> get _targetOutputs {
    switch (widget.mode) {
      case OpMode.gateway:
        return Set<String>.from(_gwOutputs);
      case OpMode.converter:
        return {_kConverters[_converter].output};
      case OpMode.io:
        return {_ioOut};
      case OpMode.custom:
        return widget.outputs;
    }
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  // ชนิดที่ต้องใช้เครือข่าย (Wi-Fi/LAN) — ใช้เตือนตอนอุปกรณ์ยังอยู่โหมด AP
  static const _networkTypes = {'tcp', 'modbus_tcp', 'api', 'mqtt', 'udp'};
  bool get _needsNetwork =>
      _networkTypes.contains(_targetInput) || _targetOutputs.any(_networkTypes.contains);

  // โหมด I/O: ต้องมี GPIO อย่างน้อย 1 ฝั่ง
  bool get _ioValid => widget.mode != OpMode.io || _ioIn == 'io' || _ioOut == 'io';

  Future<void> _apply() async {
    if (!_ioValid) {
      _snack('โหมด I/O ต้องมี GPIO อย่างน้อย 1 ฝั่ง (Input หรือ Output)');
      return;
    }
    setState(() => _saving = true);
    // เพิ่ม 'app' เสมอ เพื่อให้แอปดูค่าที่อ่านจาก Input ได้ทุกโหมด (ESP32 แค่จำค่าล่าสุดไว้ใน RAM)
    final err = await _postMode(widget.baseUrl, _targetInput, {..._targetOutputs, 'app'});
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (err == null) _applied = true;
    });
    _snack(err ?? 'บันทึกโหมดแล้ว — ต้อง restart อุปกรณ์เพื่อให้มีผลจริง');
  }

  Future<void> _restart() async {
    try {
      await http.post(Uri.parse('${widget.baseUrl}/api/restart')).timeout(_timeout);
      if (!mounted) return;
      _snack('สั่ง Restart แล้ว — รอสักครู่');
    } on TimeoutException {
      if (!mounted) return;
      _snack('สั่ง Restart แล้ว — อุปกรณ์กำลังรีบูต');
    } catch (e) {
      if (!mounted) return;
      _snack('เกิดข้อผิดพลาด: $e');
    }
  }

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Widget _configButton(IconData icon, String label, Widget page) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: const Icon(Icons.chevron_right),
        enabled: _applied,
        onTap: _applied ? () => _push(page) : null,
      ),
    );
  }

  // ปุ่ม config ของ "ปลาย" input/output ตามชนิด
  Widget _endpointButton(String type, {required bool isInput}) {
    final base = widget.baseUrl;
    switch (type) {
      case 'io':
        return _configButton(Icons.toggle_on, 'ตั้งค่า GPIO (ขา Input / ขา Output)', IoSetupPage(baseUrl: base));
      case 'tcp':
        return _configButton(
          Icons.lan,
          isInput ? 'ตั้งค่า TCP/IP (IP, PORT) + Register ↔ Key' : 'ตั้งค่า TCP/IP',
          TcpSetupPage(baseUrl: base),
        );
      case 'modbus_tcp':
        return _configButton(Icons.lan, 'ตั้งค่า TCP/IP ปลายทาง (IP, PORT, Slave ID)', OutputSetupPage(baseUrl: base));
      case 'rs485':
        return _configButton(
          Icons.settings_input_component,
          isInput ? 'ตั้งค่า RS485 + Register ↔ Key' : 'ตั้งค่า RS485 ปลายทาง (Baud, Slave ID, ...)',
          isInput ? Rs485SetupPage(baseUrl: base) : OutputSetupPage(baseUrl: base),
        );
      case 'can':
        return _configButton(Icons.settings_input_hdmi, 'ตั้งค่า CAN Bus', CanSetupPage(baseUrl: base));
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.baseUrl;
    return Scaffold(
      appBar: AppBar(title: Text(modeTitle(widget.mode))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ..._selector(),
          const SizedBox(height: 12),
          if (widget.isAp && _needsNetwork) const _ApWarning(),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _apply,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              label: const Text('ใช้โหมดนี้'),
            ),
          ),
          if (!_applied)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('กด "ใช้โหมดนี้" ก่อน จึงจะตั้งค่ารายละเอียดได้',
                  style: TextStyle(color: Colors.grey, fontSize: 12)),
            ),
          const Divider(height: 32),
          const Text('ตั้งค่ารายละเอียด', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          ..._configButtons(base),
          const Divider(height: 32),
          Card(
            child: ListTile(
              leading: const Icon(Icons.restart_alt, color: kBrandOrange),
              title: const Text('Restart อุปกรณ์'),
              subtitle: const Text('ต้อง restart หลังเปลี่ยนโหมดเพื่อให้มีผลจริง'),
              onTap: _restart,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _selector() {
    switch (widget.mode) {
      case OpMode.gateway:
        return [
          const Text('รูปแบบการเชื่อมต่อ', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'tcp', label: Text('Modbus TCP/IP'), icon: Icon(Icons.lan)),
              ButtonSegment(value: 'rs485', label: Text('Modbus RS485'), icon: Icon(Icons.settings_input_component)),
            ],
            selected: {_link},
            onSelectionChanged: (s) => setState(() => _link = s.first),
          ),
          const SizedBox(height: 16),
          const Text('ส่งข้อมูลออกไปที่', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(
            spacing: 8,
            children: [
              for (final o in const {'api': 'API', 'mqtt': 'MQTT'}.entries)
                FilterChip(
                  avatar: Icon(o.key == 'api' ? Icons.api : Icons.sensors, size: 18),
                  label: Text(o.value),
                  selected: _gwOutputs.contains(o.key),
                  onSelected: (v) => setState(() {
                    if (v) {
                      _gwOutputs.add(o.key);
                    } else if (_gwOutputs.length > 1) {
                      _gwOutputs.remove(o.key);
                    } else {
                      _snack('ต้องเลือก Output อย่างน้อย 1 อย่าง');
                    }
                  }),
                ),
            ],
          ),
        ];
      case OpMode.converter:
        return [
          const Text('รูปแบบการแปลง', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            initialValue: _converter,
            isExpanded: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            items: [
              for (var i = 0; i < _kConverters.length; i++)
                DropdownMenuItem(value: i, child: Text(_kConverters[i].label)),
            ],
            onChanged: (v) => setState(() => _converter = v ?? 0),
          ),
        ];
      case OpMode.io:
        return [
          const Text('Input', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _ioSegment(_kIoIn, _ioIn, (v) => setState(() => _ioIn = v)),
          const SizedBox(height: 16),
          const Text('Output', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _ioSegment(_kIoOut, _ioOut, (v) => setState(() => _ioOut = v)),
          if (!_ioValid)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'ต้องเลือก GPIO อย่างน้อย 1 ฝั่ง (ถ้าเป็น Modbus ทั้งคู่ ให้ใช้โหมด Gateway/Converter)',
                style: TextStyle(color: Colors.orange, fontSize: 12),
              ),
            ),
        ];
      case OpMode.custom:
        return const [];
    }
  }

  Widget _ioSegment(List<String> types, String selected, ValueChanged<String> onChanged) {
    const icons = {
      'io': Icons.toggle_on,
      'tcp': Icons.lan,
      'modbus_tcp': Icons.lan,
      'rs485': Icons.settings_input_component,
    };
    return SegmentedButton<String>(
      segments: [
        for (final t in types) ButtonSegment(value: t, label: Text(_kIoLabels[t]!), icon: Icon(icons[t])),
      ],
      selected: {selected},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }

  List<Widget> _configButtons(String base) {
    switch (widget.mode) {
      case OpMode.gateway:
        return [
          const Text('Input', style: TextStyle(color: Colors.grey)),
          _endpointButton(_link, isInput: true),
          const SizedBox(height: 8),
          const Text('Output', style: TextStyle(color: Colors.grey)),
          if (_gwOutputs.contains('api'))
            _configButton(Icons.api, 'API (URL, Method, Headers)', OutputSetupPage(baseUrl: base)),
          if (_gwOutputs.contains('mqtt'))
            _configButton(Icons.sensors, 'MQTT (Host, Port, Topic)', OutputSetupPage(baseUrl: base)),
        ];
      case OpMode.converter:
        final c = _kConverters[_converter];
        return [
          const Text('ต้นทาง', style: TextStyle(color: Colors.grey)),
          _endpointButton(c.input, isInput: true),
          const SizedBox(height: 8),
          const Text('ปลายทาง', style: TextStyle(color: Colors.grey)),
          _endpointButton(c.output, isInput: false),
        ];
      case OpMode.io:
        return [
          const Text('Input', style: TextStyle(color: Colors.grey)),
          _endpointButton(_ioIn, isInput: true),
          const SizedBox(height: 8),
          const Text('Output', style: TextStyle(color: Colors.grey)),
          // ถ้า input และ output เป็น GPIO ทั้งคู่ ใช้หน้า IoSetupPage หน้าเดียว (ตั้งทั้ง 2 ฝั่ง)
          if (!(_ioIn == 'io' && _ioOut == 'io')) _endpointButton(_ioOut, isInput: false),
        ];
      case OpMode.custom:
        return const [];
    }
  }
}

/// คำเตือนตอนอุปกรณ์ยังเป็น AP (ไม่บล็อกการเลือก)
class _ApWarning extends StatelessWidget {
  const _ApWarning();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kBrandOrange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kBrandOrange),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.wifi_off, size: 20, color: kBrandOrange),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'อุปกรณ์ยังไม่ได้เชื่อมต่อ Wi-Fi (โหมด AP) — จะยังไม่อ่านค่าและไม่ส่งข้อมูลออก '
              'จนกว่าจะเชื่อมต่อ Wi-Fi ตั้งค่าไว้ล่วงหน้าได้ โดยเฉพาะ Input/Output ที่ใช้เครือข่าย '
              '(TCP/IP, API, MQTT) จะทำงานได้หลังต่อ Wi-Fi แล้วเท่านั้น',
              style: TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
