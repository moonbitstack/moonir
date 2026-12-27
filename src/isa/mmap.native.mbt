// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Native-target W^X executable page trampoline helper.
/// Transitions a freshly written code buffer strictly `Writable -> Executable`
/// so a page is never simultaneously writable and executable (`!(w && x)`).
pub fn wx_map_and_seal(code : Bytes) -> WxPage {
  let page = WxPage::from_code(code)
  page.seal_executable()
  page
}
