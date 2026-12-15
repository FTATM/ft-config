import 'package:flutter/material.dart';
import 'package:ftconfig/theme.dart';

/// InputDecoration มาตรฐานของหน้าตั้งค่า
InputDecoration fieldDeco(String label, {String? hint, String? helper, IconData? icon}) => InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      isDense: true,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    );

/// แถวช่องกรอก n คอลัมน์ (ใส่ flex ได้)
class FieldRow extends StatelessWidget {
  const FieldRow(this.children, {super.key, this.flex});
  final List<Widget> children;
  final List<int>? flex;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(flex: flex?[i] ?? 1, child: children[i]),
        ],
      ],
    );
  }
}

/// การ์ดหัวข้อ: ไอคอนส้ม + ชื่อ + คำอธิบาย + ปุ่มด้านขวา (ถ้ามี)
class SetupSection extends StatelessWidget {
  const SetupSection({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: kBrandOrange.withValues(alpha: 0.14),
                  child: Icon(icon, size: 20, color: kBrandOrange),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      if (subtitle != null)
                        Text(subtitle!, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// ปุ่มบันทึกเต็มความกว้าง
class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.label, required this.saving, required this.onPressed});
  final String label;
  final bool saving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: saving ? null : onPressed,
        icon: saving
            ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.save),
        label: Text(label),
      ),
    );
  }
}

/// กล่องข้อความ error / ผลลัพธ์
class InfoBox extends StatelessWidget {
  const InfoBox(this.text, {super.key, this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? Colors.red : kDarkGray;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(error ? Icons.error_outline : Icons.info_outline, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: color))),
        ],
      ),
    );
  }
}

/// การ์ด 1 register: ลำดับ + Label / Address + Type / Scale + Swap
class RegisterRowCard extends StatelessWidget {
  const RegisterRowCard({
    super.key,
    required this.index,
    required this.label,
    required this.address,
    required this.scale,
    required this.type,
    required this.types,
    required this.swap,
    required this.onType,
    required this.onSwap,
    required this.onDelete,
    this.extra,
  });

  /// ส่วนเสริมที่แสดงต่อท้ายในกรอบเดียวกัน (เช่น ตั้งค่า FC อ่าน/เขียนของ RS485)
  final Widget? extra;
  final int index;
  final TextEditingController label;
  final TextEditingController address;
  final TextEditingController scale;
  final String type;
  final List<String> types;
  final bool swap;
  final ValueChanged<String> onType;
  final ValueChanged<bool> onSwap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: kBrandOrange,
                child: Text('${index + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label.text.isEmpty ? 'Register ${index + 1}' : label.text,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                tooltip: 'ลบ',
                onPressed: onDelete,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              children: [
                FieldRow([
                  TextField(controller: label, decoration: fieldDeco('Label', hint: 'temperature')),
                  TextField(controller: address, decoration: fieldDeco('Address', hint: 'M100')),
                ], flex: const [3, 2]),
                const SizedBox(height: 10),
                FieldRow([
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    isExpanded: true,
                    decoration: fieldDeco('Type'),
                    items: types.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                    onChanged: (v) => onType(v ?? 'uint16'),
                  ),
                  TextField(
                    controller: scale,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDeco('Scale'),
                  ),
                ]),
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onSwap(!swap),
                  child: Row(
                    children: [
                      Checkbox(value: swap, onChanged: (v) => onSwap(v ?? false)),
                      const Text('Swap words'),
                    ],
                  ),
                ),
                if (extra != null) ...[
                  const Divider(height: 20),
                  extra!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
