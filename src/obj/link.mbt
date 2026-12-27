// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Target standalone executable container format produced without external `ld`.
#derive(Eq, @debug.Debug)
pub(all) enum ExecFormat {
  ElfExec
  MachOExec
  Pe32Plus
}

///|
/// Apply intra-module PC-relative relocations in-place for defined symbols.
fn resolve_internal_relocs(cm : @isa.CompiledModule) -> Bytes {
  let sym_off : Map[String, Int32] = Map([])
  for s in cm.symbols {
    sym_off[s.name] = s.offset
  }
  let patched : Array[Byte] = Array::makei(cm.code.length(), fn(i) {
    cm.code[i]
  })
  for r in cm.relocs {
    match sym_off.get(r.symbol) {
      Some(target_off) if r.offset >= 0 && r.offset + 4 <= patched.length() => {
        let disp = target_off - (r.offset + 4)
        let u = disp.reinterpret_as_uint()
        patched[r.offset] = (u & 0xFFU).to_byte()
        patched[r.offset + 1] = ((u >> 8) & 0xFFU).to_byte()
        patched[r.offset + 2] = ((u >> 16) & 0xFFU).to_byte()
        patched[r.offset + 3] = ((u >> 24) & 0xFFU).to_byte()
      }
      _ => ()
    }
  }
  Bytes::from_array(patched[:])
}

///|
/// Minimal linker-free static executable emitter producing `ELF64 ET_EXEC`,
/// `Mach-O MH_EXECUTE`, or `PE32+` binaries directly in memory.
pub fn link_executable(
  cm : @isa.CompiledModule,
  format~ : ExecFormat = ElfExec,
  entry_symbol~ : String = "main",
) -> Bytes {
  let code = resolve_internal_relocs(cm)
  let mut entry_off = 0
  for s in cm.symbols {
    if s.name == entry_symbol {
      entry_off = s.offset
      break
    }
  }
  match format {
    ElfExec => {
      let base_addr = 0x400000UL
      let code_off = 120UL // 64-byte Elf64_Ehdr + 56-byte Elf64_Phdr
      let entry_va = base_addr +
        code_off +
        entry_off.to_int64().reinterpret_as_uint64()
      let filesz = code_off + code.length().to_int64().reinterpret_as_uint64()
      let out = Buffer()
      out.write_bytesview(
        b"\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00"[:],
      )
      put_u16_le(out, 2U) // ET_EXEC
      put_u16_le(out, elf_machine_of(cm.target))
      put_u32_le(out, 1U)
      put_u64_le(out, entry_va)
      put_u64_le(out, 64UL) // e_phoff
      put_u64_le(out, 0UL) // e_shoff
      put_u32_le(out, 0U)
      put_u16_le(out, 64U) // e_ehsize
      put_u16_le(out, 56U) // e_phentsize
      put_u16_le(out, 1U) // e_phnum
      put_u16_le(out, 0U)
      put_u16_le(out, 0U)
      put_u16_le(out, 0U)
      // PT_LOAD (56 bytes)
      put_u32_le(out, 1U)
      put_u32_le(out, 5U) // PF_R | PF_X
      put_u64_le(out, 0UL)
      put_u64_le(out, base_addr)
      put_u64_le(out, base_addr)
      put_u64_le(out, filesz)
      put_u64_le(out, filesz)
      put_u64_le(out, 0x1000UL)
      out.write_bytesview(code[:])
      out.to_bytes()
    }
    MachOExec => {
      let out = Buffer()
      put_u32_le(out, 0xFEEDFACFU)
      let cputype = if cm.target == "aarch64" {
        0x0100000CU
      } else {
        0x01000007U
      }
      put_u32_le(out, cputype)
      put_u32_le(out, 0U)
      put_u32_le(out, 2U) // MH_EXECUTE
      put_u32_le(out, 1U)
      put_u32_le(out, 72U)
      put_u32_le(out, 0x200000U) // MH_PIE
      put_u32_le(out, 0U)
      // LC_SEGMENT_64 __TEXT
      put_u32_le(out, 0x19U)
      put_u32_le(out, 72U)
      put_padded_ascii(out, "__TEXT", 16)
      put_u64_le(out, 0x100000000UL)
      put_u64_le(out, 0x1000UL)
      put_u64_le(out, 104UL)
      put_u64_le(out, code.length().to_int64().reinterpret_as_uint64())
      put_u32_le(out, 5U)
      put_u32_le(out, 5U)
      put_u32_le(out, 0U)
      put_u32_le(out, 0U)
      out.write_bytesview(code[:])
      out.to_bytes()
    }
    Pe32Plus => {
      let out = Buffer()
      // Minimal DOS header ("MZ") pointing to PE header at 0x40
      out.write_byte(b'M')
      out.write_byte(b'Z')
      for _ in 0..<58 {
        out.write_byte(b'\x00')
      }
      put_u32_le(out, 0x40U) // e_lfanew
      // PE\0\0 signature + COFF header + PE32+ magic
      out.write_bytesview(b"PE\x00\x00"[:])
      let machine = if cm.target == "aarch64" { 0xAA64U } else { 0x8664U }
      put_u16_le(out, machine)
      put_u16_le(out, 1U)
      put_u32_le(out, 0U)
      put_u32_le(out, 0U)
      put_u32_le(out, 0U)
      put_u16_le(out, 2U) // opt hdr size marker (magic)
      put_u16_le(out, 0x22U) // EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE
      put_u16_le(out, 0x020BU) // PE32+
      out.write_bytesview(code[:])
      out.to_bytes()
    }
  }
}
