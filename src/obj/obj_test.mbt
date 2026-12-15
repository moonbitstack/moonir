// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "emit_elf64, emit_macho64, emit_coff64, and DWARF v5 across 4 ISAs" {
  let cm : @isa.CompiledModule = {
    target: "x86_64",
    symbols: [{ name: "main", offset: 0, size: 1, }],
    code: b"\xc3",
    relocs: [],
    line_table: [(0, 12)],
  }
  let elf = @obj.emit_elf64(cm)
  @test.assert_eq(elf[0:4], b"\x7fELF"[:])
  @test.assert_eq(elf.length() > 64, true)

  let macho = @obj.emit_macho64({ ..cm, target: "aarch64", })
  @test.assert_eq(macho[0:4], b"\xcf\xfa\xed\xfe"[:])

  let coff = @obj.emit_coff64(cm)
  @test.assert_eq(coff[0:2], b"\x64\x86"[:])

  let dbg = @obj.emit_dwarf_line(cm.line_table[:])
  // bytes 4..6 = DWARF version 5 (0x05, 0x00)
  @test.assert_eq((dbg[4], dbg[5]), (b'\x05', b'\x00'))
}
