// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Emits a Mach-O 64-bit relocatable object file (`MH_OBJECT`) with
/// `__TEXT,__text` and trailing `relocation_info` entries.
pub fn emit_macho64(cm : @isa.CompiledModule) -> Bytes {
  let out = Buffer()
  let code_len = cm.code.length()
  let reloff = 184 + code_len
  let nreloc = cm.relocs.length()

  put_u32_le(out, 0xFEEDFACFU) // MH_MAGIC_64
  let cputype = if cm.target == "aarch64" { 0x0100000CU } else { 0x01000007U }
  put_u32_le(out, cputype)
  put_u32_le(out, 0U)
  put_u32_le(out, 1U) // MH_OBJECT
  put_u32_le(out, 1U) // LC_SEGMENT_64
  put_u32_le(out, 152U)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)

  put_u32_le(out, 0x19U) // LC_SEGMENT_64
  put_u32_le(out, 152U)
  put_padded_ascii(out, "", 16)
  put_u64_le(out, 0UL)
  put_u64_le(out, code_len.to_int64().reinterpret_as_uint64())
  put_u64_le(out, 184UL)
  put_u64_le(out, code_len.to_int64().reinterpret_as_uint64())
  put_u32_le(out, 7U)
  put_u32_le(out, 5U)
  put_u32_le(out, 1U)
  put_u32_le(out, 0U)

  put_padded_ascii(out, "__text", 16)
  put_padded_ascii(out, "__TEXT", 16)
  put_u64_le(out, 0UL)
  put_u64_le(out, code_len.to_int64().reinterpret_as_uint64())
  put_u32_le(out, 184U)
  put_u32_le(out, 4U)
  put_u32_le(out, if nreloc > 0 { reloff.reinterpret_as_uint() } else { 0U })
  put_u32_le(out, nreloc.reinterpret_as_uint())
  put_u32_le(out, 0x80000400U)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)
  put_u32_le(out, 0U)

  out.write_bytesview(cm.code[:])
  for i = 0; i < nreloc; i = i + 1 {
    let r = cm.relocs[i]
    put_u32_le(out, r.offset.reinterpret_as_uint())
    let r_type = if cm.target == "aarch64" { 2U } else { 2U }
    let info = ((i + 1).reinterpret_as_uint() & 0xFFFFFFU) |
      (1U << 24) |
      (2U << 25) |
      (1U << 27) |
      (r_type << 28)
    put_u32_le(out, info)
  }
  out.to_bytes()
}
