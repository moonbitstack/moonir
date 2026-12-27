// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
fn elf_reloc_type(target : String, kind : String) -> UInt32 {
  match (target, kind) {
    ("x86_64", "PC32") => 2U // R_X86_64_PC32
    ("aarch64", "CALL26") => 283U // R_AARCH64_CALL26
    ("aarch64", "JUMP26") => 282U // R_AARCH64_JUMP26
    ("riscv64", "CALL26") => 18U // R_RISCV_CALL
    ("loongarch64", "CALL26") => 64U // R_LARCH_B26
    _ => 2U
  }
}

///|
/// Emits a zero-dependency ELF64 relocatable object file (`.o`) containing
/// `.text`, `.rela.text`, `.debug_line`, `.debug_info`, `.eh_frame`,
/// `.shstrtab`, `.strtab`, and `.symtab`.
pub fn emit_elf64(cm : @isa.CompiledModule) -> Bytes {
  let debug_line = emit_dwarf_line(cm.line_table[:])
  let debug_info = emit_dwarf_info(cm)
  let eh_frame = emit_eh_frame(cm.code.length())

  let shstr = Buffer()
  shstr.write_byte(b'\x00')
  let off_text_name = shstr.length()
  put_cstr(shstr, ".text")
  let off_rela_name = shstr.length()
  put_cstr(shstr, ".rela.text")
  let off_dbg_name = shstr.length()
  put_cstr(shstr, ".debug_line")
  let off_info_name = shstr.length()
  put_cstr(shstr, ".debug_info")
  let off_eh_name = shstr.length()
  put_cstr(shstr, ".eh_frame")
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
  for _ in 0..<24 {
    symtab.write_byte(b'\x00')
  }
  let sym_index : Map[String, Int32] = Map([])
  for i = 0; i < cm.symbols.length(); i = i + 1 {
    let sym = cm.symbols[i]
    let name_off = strtab.length()
    put_cstr(strtab, sym.name)
    put_u32_le(symtab, name_off.reinterpret_as_uint())
    symtab.write_byte(b'\x12') // STB_GLOBAL | STT_FUNC
    symtab.write_byte(b'\x00')
    put_u16_le(symtab, 1U)
    put_u64_le(symtab, sym.offset.to_int64().reinterpret_as_uint64())
    put_u64_le(symtab, sym.size.to_int64().reinterpret_as_uint64())
    sym_index[sym.name] = i + 1
  }
  for r in cm.relocs {
    if !sym_index.contains(r.symbol) {
      let name_off = strtab.length()
      put_cstr(strtab, r.symbol)
      put_u32_le(symtab, name_off.reinterpret_as_uint())
      symtab.write_byte(b'\x10') // STB_GLOBAL | STT_NOTYPE (extern)
      symtab.write_byte(b'\x00')
      put_u16_le(symtab, 0U)
      put_u64_le(symtab, 0UL)
      put_u64_le(symtab, 0UL)
      sym_index[r.symbol] = sym_index.length() + 1
    }
  }
  let str_bytes = strtab.to_bytes()
  let sym_bytes = symtab.to_bytes()

  // Elf64_Rela: r_offset (8), r_info (8), r_addend (8)
  let rela = Buffer()
  for r in cm.relocs {
    let sidx = sym_index
      .get(r.symbol)
      .unwrap_or(0)
      .to_int64()
      .reinterpret_as_uint64()
    let rty = elf_reloc_type(cm.target, r.kind).to_uint64()
    put_u64_le(rela, r.offset.to_int64().reinterpret_as_uint64())
    put_u64_le(rela, (sidx << 32) | rty)
    let addend : UInt64 = if cm.target == "x86_64" {
      0xFFFFFFFFFFFFFFFCUL
    } else {
      0UL
    }
    put_u64_le(rela, addend)
  }
  let rela_bytes = rela.to_bytes()

  let text_off = 64
  let rela_off = text_off + cm.code.length()
  let dbg_off = rela_off + rela_bytes.length()
  let info_off = dbg_off + debug_line.length()
  let eh_off = info_off + debug_info.length()
  let shstr_off = eh_off + eh_frame.length()
  let str_off = shstr_off + shstr_bytes.length()
  let sym_off = str_off + str_bytes.length()
  let shoff = sym_off + sym_bytes.length()

  let out = Buffer()
  out.write_bytesview(
    b"\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00"[:],
  )
  put_u16_le(out, 1U) // ET_REL
  put_u16_le(out, elf_machine_of(cm.target))
  put_u32_le(out, 1U)
  put_u64_le(out, 0UL)
  put_u64_le(out, 0UL)
  put_u64_le(out, shoff.to_int64().reinterpret_as_uint64())
  put_u32_le(out, 0U)
  put_u16_le(out, 64U)
  put_u16_le(out, 0U)
  put_u16_le(out, 0U)
  put_u16_le(out, 64U)
  put_u16_le(out, 9U) // 9 sections
  put_u16_le(out, 6U) // .shstrtab index

  out.write_bytesview(cm.code[:])
  out.write_bytesview(rela_bytes[:])
  out.write_bytesview(debug_line[:])
  out.write_bytesview(debug_info[:])
  out.write_bytesview(eh_frame[:])
  out.write_bytesview(shstr_bytes[:])
  out.write_bytesview(str_bytes[:])
  out.write_bytesview(sym_bytes[:])

  let shdr = fn(
    name : Int32,
    ty : UInt32,
    flags : UInt64,
    off : Int32,
    sz : Int32,
    link : UInt32,
    info : UInt32,
    ent : UInt64,
  ) {
    put_u32_le(out, name.reinterpret_as_uint())
    put_u32_le(out, ty)
    put_u64_le(out, flags)
    put_u64_le(out, 0UL)
    put_u64_le(out, off.to_int64().reinterpret_as_uint64())
    put_u64_le(out, sz.to_int64().reinterpret_as_uint64())
    put_u32_le(out, link)
    put_u32_le(out, info)
    put_u64_le(out, 8UL)
    put_u64_le(out, ent)
  }

  shdr(0, 0U, 0UL, 0, 0, 0U, 0U, 0UL)
  shdr(off_text_name, 1U, 6UL, text_off, cm.code.length(), 0U, 0U, 0UL)
  shdr(off_rela_name, 4U, 0x40UL, rela_off, rela_bytes.length(), 8U, 1U, 24UL)
  shdr(off_dbg_name, 1U, 0UL, dbg_off, debug_line.length(), 0U, 0U, 0UL)
  shdr(off_info_name, 1U, 0UL, info_off, debug_info.length(), 0U, 0U, 0UL)
  shdr(off_eh_name, 1U, 2UL, eh_off, eh_frame.length(), 0U, 0U, 0UL)
  shdr(off_shstr_name, 3U, 0UL, shstr_off, shstr_bytes.length(), 0U, 0U, 0UL)
  shdr(off_str_name, 3U, 0UL, str_off, str_bytes.length(), 0U, 0U, 0UL)
  shdr(off_sym_name, 2U, 0UL, sym_off, sym_bytes.length(), 7U, 1U, 24UL)
  out.to_bytes()
}
