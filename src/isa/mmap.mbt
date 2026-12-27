// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Portable non-native W^X page sealing helper (used on js/wasm/wasm-gc).
pub fn wx_map_and_seal(code : Bytes) -> WxPage {
  let page = WxPage::from_code(code)
  page.seal_executable()
  page
}
