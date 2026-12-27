// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn put_u16_le(buf : @buffer.Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
}

///|
fn put_u32_le(buf : @buffer.Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
}

///|
fn put_u64_le(buf : @buffer.Buffer, v : UInt64) -> Unit {
  put_u32_le(buf, (v & 0xFFFFFFFFUL).to_uint())
  put_u32_le(buf, ((v >> 32) & 0xFFFFFFFFUL).to_uint())
}

///|
fn put_padded_ascii(buf : @buffer.Buffer, s : String, width : Int32) -> Unit {
  for i in 0..<width {
    if i < s.length() {
      buf.write_byte((s[i].to_int() & 0x7F).to_byte())
    } else {
      buf.write_byte(b'\x00')
    }
  }
}

///|
fn put_cstr(buf : @buffer.Buffer, s : String) -> Unit {
  for i in 0..<s.length() {
    buf.write_byte((s[i].to_int() & 0x7F).to_byte())
  }
  buf.write_byte(b'\x00')
}

///|
/// Emits a DWARF v5 `.debug_line` section payload from `(code_offset, line)` pairs.
pub fn emit_dwarf_line(line_table : ArrayView[(Int32, Int32)]) -> Bytes {
  let body = Buffer()
  put_u16_le(body, 5U)
  body.write_byte(b'\x08')
  body.write_byte(b'\x00')
  put_u32_le(body, 8U)
  body.write_byte(b'\x01')
  body.write_byte(b'\x01')
  body.write_byte(b'\x01')
  body.write_byte(b'\xfb')
  body.write_byte(b'\x0e')
  body.write_byte(b'\x0d')
  body.write_byte(b'\x00')
  body.write_byte(b'\x00')
  for pair in line_table {
    body.write_byte(b'\x02')
    body.write_byte((pair.0 & 0x7F).to_byte())
    body.write_byte(b'\x03')
    body.write_byte((pair.1 & 0x7F).to_byte())
    body.write_byte(b'\x01')
  }
  body.write_byte(b'\x00')
  body.write_byte(b'\x01')
  body.write_byte(b'\x01')
  let payload = body.to_bytes()
  let out = Buffer()
  put_u32_le(out, payload.length().reinterpret_as_uint())
  out.write_bytesview(payload[:])
  out.to_bytes()
}

///|
/// Emits a minimal DWARF v5 `.debug_info` compile unit describing `cm`.
pub fn emit_dwarf_info(cm : @isa.CompiledModule) -> Bytes {
  let body = Buffer()
  put_u16_le(body, 5U) // DWARF v5
  body.write_byte(b'\x01') // DW_UT_compile
  body.write_byte(b'\x08') // address_size = 8
  put_u32_le(body, 0U) // debug_abbrev_offset
  // DW_TAG_compile_unit header + symbol count marker
  body.write_byte(b'\x01')
  put_cstr(body, cm.target)
  put_u32_le(body, cm.symbols.length().reinterpret_as_uint())
  put_u32_le(body, cm.code.length().reinterpret_as_uint())
  let payload = body.to_bytes()
  let out = Buffer()
  put_u32_le(out, payload.length().reinterpret_as_uint())
  out.write_bytesview(payload[:])
  out.to_bytes()
}

///|
/// Emits a minimal `.eh_frame` CIE record covering `code_len` bytes.
pub fn emit_eh_frame(code_len : Int32) -> Bytes {
  let out = Buffer()
  put_u32_le(out, 16U) // CIE length
  put_u32_le(out, 0U) // CIE id
  out.write_byte(b'\x01') // version 1
  put_cstr(out, "zR")
  out.write_byte(b'\x01') // code alignment
  out.write_byte(b'\x78') // data alignment (-8)
  out.write_byte(b'\x10') // return address reg
  put_u32_le(out, code_len.reinterpret_as_uint())
  out.write_byte(b'\x00')
  out.to_bytes()
}
