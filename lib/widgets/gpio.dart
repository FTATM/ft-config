// ตรวจเลขขา GPIO ของ ESP32 (WROOM) ก่อนส่งไปบันทึกที่บอร์ด
// firmware ไม่ได้ตรวจเอง และค่าถูกเก็บถาวรใน NVS ขาที่ผิด (เช่น 6-11)
// ทำให้บอร์ด watchdog reset วนไม่จบ ต้องล้าง flash ถึงจะกลับมาใช้ได้

const Set<int> _blockedPins = {0, 1, 2, 3, 6, 7, 8, 9, 10, 11, 12, 15};
const Set<int> _inputOnlyPins = {34, 35, 36, 39};
const Set<int> _ioPins = {4, 5, 13, 14, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33};

/// คืนข้อความ error ถ้าใช้ขานี้ไม่ได้ หรือ null ถ้าบันทึกได้
///
/// ช่องว่าง = ใช้ค่า default ของหน้านั้น
/// [output] = ESP32 ต้องสั่งสัญญาณออกที่ขานี้
/// [allowUnused] = ยอมให้ใส่ -1 (ไม่ใช้ขานี้)
String? gpioError(String field, String text, {bool output = false, bool allowUnused = false}) {
  final value = text.trim();
  if (value.isEmpty) return null;

  final pin = int.tryParse(value);
  if (pin == null) return '$field: "$value" ไม่ใช่เลขขา GPIO';
  if (pin == -1 && allowUnused) return null;

  if (_blockedPins.contains(pin)) {
    return '$field: ห้ามใช้ GPIO $pin (ขา 0-3, 6-12 และ 15 สงวนไว้สำหรับ boot, USB serial และ flash)';
  }
  if (_inputOnlyPins.contains(pin)) {
    return output ? '$field: GPIO $pin เป็น input ได้อย่างเดียว' : null;
  }
  if (!_ioPins.contains(pin)) return '$field: ไม่มี GPIO $pin ให้ใช้งาน';
  return null;
}
