import 'dart:convert';
import 'dart:typed_data';

/// Writes a small, dependency-free Open XML workbook using stored ZIP entries.
Uint8List reportExcel(List<List<Object>> rows) {
  const escape = HtmlEscape();
  String column(int index) {
    var result = '';
    var n = index + 1;
    while (n > 0) {
      n--;
      result = '${String.fromCharCode(65 + n % 26)}$result';
      n ~/= 26;
    }
    return result;
  }

  final sheet = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
  );
  for (var r = 0; r < rows.length; r++) {
    sheet.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final value = rows[r][c];
      final ref = '${column(c)}${r + 1}';
      if (value is num && value.isFinite) {
        sheet.write('<c r="$ref"><v>$value</v></c>');
      } else {
        sheet.write(
          '<c r="$ref" t="inlineStr"><is><t xml:space="preserve">'
          '${escape.convert(value.toString())}</t></is></c>',
        );
      }
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');
  final files = <String, String>{
    '[Content_Types].xml':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>',
    '_rels/.rels':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Bao cao" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>',
    'xl/worksheets/sheet1.xml': sheet.toString(),
  };
  final zip = _StoredZip();
  for (final entry in files.entries) {
    zip.add(entry.key, utf8.encode(entry.value));
  }
  return zip.finish();
}

class _StoredZip {
  final _bytes = BytesBuilder(copy: false);
  final _central = BytesBuilder(copy: false);

  void _u16(BytesBuilder out, int value) =>
      out.add([value & 255, (value >> 8) & 255]);
  void _u32(BytesBuilder out, int value) {
    _u16(out, value);
    _u16(out, value >> 16);
  }

  int _crc32(List<int> bytes) {
    var crc = 0xffffffff;
    for (final byte in bytes) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        crc = (crc >>> 1) ^ ((crc & 1) == 1 ? 0xedb88320 : 0);
      }
    }
    return (crc ^ 0xffffffff) & 0xffffffff;
  }

  void add(String path, List<int> data) {
    final name = utf8.encode(path);
    final crc = _crc32(data);
    final offset = _bytes.length;
    _u32(_bytes, 0x04034b50);
    for (final n in [20, 0x800, 0, 0, 0x21]) {
      _u16(_bytes, n);
    }
    _u32(_bytes, crc);
    _u32(_bytes, data.length);
    _u32(_bytes, data.length);
    _u16(_bytes, name.length);
    _u16(_bytes, 0);
    _bytes.add(name);
    _bytes.add(data);

    _u32(_central, 0x02014b50);
    for (final n in [20, 20, 0x800, 0, 0, 0x21]) {
      _u16(_central, n);
    }
    _u32(_central, crc);
    _u32(_central, data.length);
    _u32(_central, data.length);
    for (final n in [name.length, 0, 0, 0, 0]) {
      _u16(_central, n);
    }
    _u32(_central, 0);
    _u32(_central, offset);
    _central.add(name);
  }

  Uint8List finish() {
    final offset = _bytes.length;
    final central = _central.takeBytes();
    _bytes.add(central);
    _u32(_bytes, 0x06054b50);
    for (final n in [0, 0, 5, 5]) {
      _u16(_bytes, n);
    }
    _u32(_bytes, central.length);
    _u32(_bytes, offset);
    _u16(_bytes, 0);
    return _bytes.takeBytes();
  }
}
