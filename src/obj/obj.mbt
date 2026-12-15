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
  put_u16_le(body, 5U) // DWARF version 5
  body.write_byte(b'\x08') // address_size = 8
  body.write_byte(b'\x00') // segment_selector_size = 0
  put_u32_le(body, 8U) // header_length
  body.write_byte(b'\x01') // minimum_instruction_length
  body.write_byte(b'\x01') // maximum_operations_per_instruction
  body.write_byte(b'\x01') // default_is_stmt
  body.write_byte(b'\xfb') // line_base (-5)
  body.write_byte(b'\x0e') // line_range (14)
  body.write_byte(b'\x0d') // opcode_base (13)
  body.write_byte(b'\x00') // dir count = 0
  body.write_byte(b'\x00') // file count = 0
  for pair in line_table {
    body.write_byte(b'\x02') // DW_LNS_advance_pc
    body.write_byte((pair.0 & 0x7F).to_byte())
    body.write_byte(b'\x03') // DW_LNS_advance_line
    body.write_byte((pair.1 & 0x7F).to_byte())
    body.write_byte(b'\x01') // DW_LNS_copy
  }
  body.write_byte(b'\x00') // extended op
  body.write_byte(b'\x01')
  body.write_byte(b'\x01') // DW_LNE_end_sequence
  let payload = body.to_bytes()
  let out = Buffer()
  put_u32_le(out, payload.length().reinterpret_as_uint())
  out.write_bytesview(payload[:])
  out.to_bytes()
}

///|
fn elf_machine_of(target : String) -> UInt32 {
  match target {
    "x86_64" => 62U
    "aarch64" => 183U
    "riscv64" => 243U
    "loongarch64" => 258U
    _ => 62U
  }
}

///|
/// Emits a zero-dependency ELF64 relocatable object file (`.o`) containing
/// `.text`, `.debug_line`, `.strtab`, `.shstrtab`, and `.symtab`.
pub fn emit_elf64(cm : @isa.CompiledModule) -> Bytes {
  let debug_line = emit_dwarf_line(cm.line_table[:])
  let shstr = Buffer()
  shstr.write_byte(b'\x00')
  let off_text_name = shstr.length()
  put_cstr(shstr, ".text")
  let off_dbg_name = shstr.length()
  put_cstr(shstr, ".debug_line")
  let off_shstr_name = shstr.length()
  put_cstr(shstr, ".shstrtab")
  let off_str_name = shstr.length()
  put_cstr(shstr, ".strtab")
  let off_sym_name = shstr.length()
  put_cstr(shstr, ".symtab")
  let shstr_bytes = shstr.to_bytes()

  let strtab = Buffer()
  strtab.write_byte(b'\x00')
  let symtab = Buffer()
  // Null symbol (24 bytes)
  for _ in 0..<24 {
    symtab.write_byte(b'\x00')
  }
  for sym in cm.symbols {
    let name_off = strtab.length()
    put_cstr(strtab, sym.name)
    put_u32_le(symtab, name_off.reinterpret_as_uint())
    symtab.write_byte(b'\x12') // STB_GLOBAL | STT_FUNC
    symtab.write_byte(b'\x00')
    put_u16_le(symtab, 1U) // shndx = .text
    put_u64_le(symtab, sym.offset.to_int64().reinterpret_as_uint64())
    put_u64_le(symtab, sym.size.to_int64().reinterpret_as_uint64())
  }
  let str_bytes = strtab.to_bytes()
  let sym_bytes = symtab.to_bytes()

  let text_off = 64
  let dbg_off = text_off + cm.code.length()
  let shstr_off = dbg_off + debug_line.length()
  let str_off = shstr_off + shstr_bytes.length()
  let sym_off = str_off + str_bytes.length()
  let shoff = sym_off + sym_bytes.length()

  let out = Buffer()
  // 64-byte ELF64 header
  out.write_bytesview(
    b"\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00"[:],
  )
  put_u16_le(out, 1U) // ET_REL
  put_u16_le(out, elf_machine_of(cm.target))
  put_u32_le(out, 1U) // EV_CURRENT
  put_u64_le(out, 0UL) // e_entry
  put_u64_le(out, 0UL) // e_phoff
  put_u64_le(out, shoff.to_int64().reinterpret_as_uint64())
  put_u32_le(out, 0U) // e_flags
  put_u16_le(out, 64U) // e_ehsize
  put_u16_le(out, 0U)
  put_u16_le(out, 0U)
  put_u16_le(out, 64U) // e_shentsize
  put_u16_le(out, 6U) // e_shnum
  put_u16_le(out, 3U) // e_shstrndx (.shstrtab)

  out.write_bytesview(cm.code[:])
  out.write_bytesview(debug_line[:])
  out.write_bytesview(shstr_bytes[:])
  out.write_bytesview(str_bytes[:])
  out.write_bytesview(sym_bytes[:])

  fn write_shdr(
    name : Int32,
    ty : UInt32,
    flags : UInt64,
    off : Int32,
    sz : Int32,
    link : UInt32,
    info : UInt32,
    entsize : UInt64,
  ) -> Unit {
    put_u32_le(out, name.reinterpret_as_uint())
    put_u32_le(out, ty)
    put_u64_le(out, flags)
    put_u64_le(out, 0UL)
    put_u64_le(out, off.to_int64().reinterpret_as_uint64())
    put_u64_le(out, sz.to_int64().reinterpret_as_uint64())
    put_u32_le(out, link)
    put_u32_le(out, info)
    put_u64_le(out, 8UL)
    put_u64_le(out, entsize)
  }

  write_shdr(0, 0U, 0UL, 0, 0, 0U, 0U, 0UL)
  write_shdr(off_text_name, 1U, 6UL, text_off, cm.code.length(), 0U, 0U, 0UL)
  write_shdr(off_dbg_name, 1U, 0UL, dbg_off, debug_line.length(), 0U, 0U, 0UL)
  write_shdr(
    off_shstr_name,
    3U,
    0UL,
    shstr_off,
    shstr_bytes.length(),
    0U,
    0U,
    0UL,
  )
  write_shdr(off_str_name, 3U, 0UL, str_off, str_bytes.length(), 0U, 0U, 0UL)
  write_shdr(off_sym_name, 2U, 0UL, sym_off, sym_bytes.length(), 4U, 1U, 24UL)
  out.to_bytes()
}

///|
/// Emits a Mach-O 64-bit relocatable object file (`MH_OBJECT`).
pub fn emit_macho64(cm : @isa.CompiledModule) -> Bytes {
  let out = Buffer()
  put_u32_le(out, 0xFEEDFACFU) // MH_MAGIC_64
  let cputype = if cm.target == "aarch64" { 0x0100000CU } else { 0x01000007U }
  put_u32_le(out, cputype)
  put_u32_le(out, 0U) // cpusubtype
  put_u32_le(out, 1U) // MH_OBJECT
  put_u32_le(out, 1U) // ncmds = 1 (LC_SEGMENT_64)
  put_u32_le(out, 152U) // sizeofcmds (72 + 80)
  put_u32_le(out, 0U) // flags
  put_u32_le(out, 0U) // reserved

  // LC_SEGMENT_64 (72 bytes) + 1 section_64 (80 bytes)
  put_u32_le(out, 0x19U) // LC_SEGMENT_64
  put_u32_le(out, 152U)
  put_padded_ascii(out, "", 16)
  put_u64_le(out, 0UL)
  put_u64_le(out, cm.code.length().to_int64().reinterpret_as_uint64())
  put_u64_le(out, 184UL) // fileoff = 32 + 152
  put_u64_le(out, cm.code.length().to_int64().reinterpret_as_uint64())
  put_u32_le(out, 7U)
  put_u32_le(out, 5U)
  put_u32_le(out, 1U) // nsects
  put_u32_le(out, 0U)

  put_padded_ascii(out, "__text", 16)
  put_padded_ascii(out, "__TEXT", 16)
  put_u64_le(out, 0UL)
  put_u64_le(out, cm.code.length().to_int64().reinterpret_as_uint64())
  put_u32_le(out, 184U)
  put_u32_le(out, 4U)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)
  put_u32_le(out, 0x80000400U) // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)

  out.write_bytesview(cm.code[:])
  out.to_bytes()
}

///|
/// Emits a PE/COFF 64-bit relocatable object file (`.obj`).
pub fn emit_coff64(cm : @isa.CompiledModule) -> Bytes {
  let out = Buffer()
  let machine = if cm.target == "aarch64" { 0xAA64U } else { 0x8664U }
  put_u16_le(out, machine)
  put_u16_le(out, 1U) // NumberOfSections
  put_u32_le(out, 0U) // TimeDateStamp
  put_u32_le(out, 60U + cm.code.length().reinterpret_as_uint()) // PointerToSymbolTable
  put_u32_le(out, 0U) // NumberOfSymbols
  put_u16_le(out, 0U) // SizeOfOptionalHeader
  put_u16_le(out, 0U) // Characteristics

  // 40-byte .text section header
  put_padded_ascii(out, ".text", 8)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)
  put_u32_le(out, cm.code.length().reinterpret_as_uint())
  put_u32_le(out, 60U) // PointerToRawData
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)
  put_u16_le(out, 0U)
  put_u16_le(out, 0U)
  put_u32_le(out, 0x60000020U) // CNT_CODE | MEM_EXECUTE | MEM_READ

  out.write_bytesview(cm.code[:])
  out.to_bytes()
}
