// Tests for the docs deck glue: the parser builds a valid SSA function and the
// exported runner reports the same numbers the engine emits to the browser.

///|
test "deck parser builds an evaluable function" {
  let source = "func add_mul(a: i32, b: i32) -> i32 {\nentry:\n  %sum = add %a, %b\n  %two = const.i32 2\n  %prod = mul %sum, %two\n  ret %prod\n}\n"
  let (func, names) = parse_deck(source)
  assert_eq(names, ["a", "b"])
  assert_eq(func.name, "add_mul")
  let deck = @moonir.Module::new("t")
  deck.add_function(func)
  assert_eq(@moonir.eval_module_i32(deck, "add_mul", [3, 4][:]), 14)
}

///|
test "deck parser rejects malformed decks" {
  let message = try {
    let _ = parse_deck(
      "func broken(a: i32) -> i32 {\nentry:\n  ret %missing\n}\n",
    )
    ""
  } catch {
    DeckError(msg) => msg
  }
  assert_true(message.contains("undefined value"))
  let empty = try {
    let _ = parse_deck("   \n# only a comment\n")
    ""
  } catch {
    DeckError(msg) => msg
  }
  assert_true(empty.contains("empty"))
}

///|
test "exported runner optimises and re-emits a deck" {
  let source = "func slot_math(a: i32) -> i32 {\nentry:\n  %slot = alloca i32\n  store %slot, %a\n  %v = load %slot\n  %two = const.i32 2\n  %prod = mul %v, %two\n  %dead = add %a, %two\n  ret %prod\n}\n"
  let json = moonir_run(
    source, "mem2reg,const_fold,sccp,gvn,egraph,licm,dce", "21",
  )
  assert_true(json.contains("\"ok\":true"))
  assert_true(json.contains("\"bytes\":46"))
  assert_true(json.contains("\"roundtrip_ok\":true"))
  assert_true(json.contains("\"same\":true"))
  assert_true(json.contains("\"llvm_valid\":true"))
  assert_true(json.contains("\"verified\":true"))
  let empty_json = moonir_run(source, "", "21")
  assert_true(empty_json.contains("\"error\""))
  assert_true(empty_json.contains("\"wasm_ok\":false"))
}

///|
test "presets are valid decks" {
  assert_eq(presets.length(), 4)
  for item in presets {
    let (id, _, source) = item
    let (func, _) = parse_deck(source)
    @moonir.verify_function(func)
    assert_true(func.name != "")
    assert_true(id != "")
  }
}
