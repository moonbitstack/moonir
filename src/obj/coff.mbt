// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Emits a PE/COFF 64-bit relocatable object file (`.obj`) with `.text`
/// and COFF relocation records.
pub fn emit_coff64(cm : @isa.CompiledModule) -> Bytes {
  let out = Buffer()
  let code_len = cm.code.length()
  let nreloc = cm.relocs.length()
  let reloff = 60 + code_len
  let machine = if cm.target == "aarch64" { 0xAA64U } else { 0x8664U }

  put_u16_le(out, machine)
  put_u16_le(out, 1U)
  put_u32_le(out, 0U)
  put_u32_le(out, (reloff + nreloc * 10).reinterpret_as_uint())
  put_u32_le(out, 0U)
  put_u16_le(out, 0U)
  put_u16_le(out, 0U)

  put_padded_ascii(out, ".text", 8)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)
  put_u32_le(out, code_len.reinterpret_as_uint())
  put_u32_le(out, 60U)
  put_u32_le(out, if nreloc > 0 { reloff.reinterpret_as_uint() } else { 0U })
  put_u32_le(out, 0U)
  put_u16_le(out, nreloc.reinterpret_as_uint())
  put_u16_le(out, 0U)
  put_u32_le(out, 0x60000020U)

  out.write_bytesview(cm.code[:])
  for i = 0; i < nreloc; i = i + 1 {
    let r = cm.relocs[i]
    put_u32_le(out, r.offset.reinterpret_as_uint())
    put_u32_le(out, i.reinterpret_as_uint())
    put_u16_le(out, if cm.target == "aarch64" { 3U } else { 4U })
  }
  out.to_bytes()
}
