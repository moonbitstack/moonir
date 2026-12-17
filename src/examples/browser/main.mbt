// Exports consumed by the docs pages: preset decks and one compile/optimise/emit
// run returning all listing data as JSON.

///|
let presets : Array[(String, String, String)] = [
  (
    "add_mul", "Add then double", "func add_mul(a: i32, b: i32) -> i32 {\nentry:\n  %sum = add %a, %b\n  %two = const.i32 2\n  %prod = mul %sum, %two\n  ret %prod\n}\n",
  ),
  (
    "mem2reg", "Promote a stack slot", "func slot_math(a: i32) -> i32 {\nentry:\n  %slot = alloca i32\n  store %slot, %a\n  %v = load %slot\n  %two = const.i32 2\n  %prod = mul %v, %two\n  %dead = add %a, %two\n  ret %prod\n}\n",
  ),
  (
    "loop_inv", "Loop invariant hoist", "func loop_inv(p0: i32, p1: i32) -> i32 {\nentry:\n  %c0 = const.i32 0\n  br hdr(%c0, %p1)\nhdr(%acc: i32, %i: i32):\n  %z = const.i32 0\n  %gt = cmp.gt %i, %z\n  cbr %gt, body, exit\nbody:\n  %c7 = const.i32 7\n  %inv = add %p0, %c7\n  %next_acc = add %acc, %inv\n  %c1 = const.i32 1\n  %next_i = sub %i, %c1\n  br hdr(%next_acc, %next_i)\nexit:\n  ret %acc\n}\n",
  ),
  (
    "branch", "Branch and merge", "func abs_diff(a: i32, b: i32) -> i32 {\nentry:\n  %gt = cmp.gt %a, %b\n  cbr %gt, then_b, else_b\nthen_b:\n  %d1 = sub %a, %b\n  ret %d1\nelse_b:\n  %d2 = sub %b, %a\n  ret %d2\n}\n",
  ),
]

///|
/// The preset decks as a JSON array of `{id, title, source}`.
#export_name("moonir_presets")
pub fn moonir_presets() -> String {
  let sb = StringBuilder()
  sb.write_string("[")
  for i = 0; i < presets.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(",")
    }
    let (id, title, source) = presets[i]
    sb.write_string("{\"id\":")
    sb.write_string(json_str(id))
    sb.write_string(",\"title\":")
    sb.write_string(json_str(title))
    sb.write_string(",\"source\":")
    sb.write_string(json_str(source))
    sb.write_string("}")
  }
  sb.write_string("]")
  sb.to_string()
}

///|
priv struct SwitchState {
  mut mem2reg : Bool
  mut const_fold : Bool
  mut sccp : Bool
  mut gvn : Bool
  mut egraph : Bool
  mut licm : Bool
  mut dce : Bool
}

///|
fn parse_switches(text : String) -> SwitchState {
  let state : SwitchState = {
    mem2reg: false,
    const_fold: false,
    sccp: false,
    gvn: false,
    egraph: false,
    licm: false,
    dce: false,
  }
  let stripped = trim_string(text)
  if stripped == "" {
    return state
  }
  for part in split_char(stripped, ',') {
    match trim_string(part) {
      "mem2reg" => state.mem2reg = true
      "const_fold" => state.const_fold = true
      "sccp" => state.sccp = true
      "gvn" => state.gvn = true
      "egraph" => state.egraph = true
      "licm" => state.licm = true
      "dce" => state.dce = true
      "all" | "o3" => {
        state.mem2reg = true
        state.const_fold = true
        state.sccp = true
        state.gvn = true
        state.egraph = true
        state.licm = true
        state.dce = true
      }
      _ => ()
    }
  }
  state
}

///|
fn switches_json(state : SwitchState) -> String {
  let names : Array[String] = []
  if state.mem2reg {
    names.push("mem2reg")
  }
  if state.const_fold {
    names.push("const_fold")
  }
  if state.sccp {
    names.push("sccp")
  }
  if state.gvn {
    names.push("gvn")
  }
  if state.egraph {
    names.push("egraph")
  }
  if state.licm {
    names.push("licm")
  }
  if state.dce {
    names.push("dce")
  }
  let sb = StringBuilder()
  sb.write_string("[")
  for i = 0; i < names.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(",")
    }
    sb.write_string(json_str(names[i]))
  }
  sb.write_string("]")
  sb.to_string()
}

///|
fn error_json(message : String) -> String {
  "{\"ok\":false,\"error\":" + json_str(message) + "}"
}

///|
fn parse_args(text : String) -> Array[Int32] raise DeckError {
  let out : Array[Int32] = []
  let stripped = trim_string(text)
  if stripped == "" {
    return out
  }
  for part in split_char(stripped, ',') {
    out.push(parse_i32_text(part))
  }
  out
}

///|
fn args_json(args : Array[Int32]) -> String {
  let sb = StringBuilder()
  sb.write_string("[")
  for i = 0; i < args.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(",")
    }
    sb.write_string(args[i].to_string())
  }
  sb.write_string("]")
  sb.to_string()
}

///|
fn run_deck(
  source : String,
  flags : String,
  args_text : String,
) -> String raise DeckError {
  let (original, param_names) = parse_deck(source)
  @moonir.verify_function(original) catch {
    err =>
      raise DeckError("verifier refused the input: " + Show::to_string(err))
  }
  let args = parse_args(args_text)
  let switches = parse_switches(flags)
  let config : @moonir.PassConfig = {
    mem2reg: switches.mem2reg,
    const_fold: switches.const_fold,
    sccp: switches.sccp,
    gvn: switches.gvn,
    egraph: switches.egraph,
    licm: switches.licm,
    dce: switches.dce,
  }
  let pipeline = @moonir.PassPipeline::from_config(config)
  let (opt_input, _) = parse_deck(source)
  let optimised = pipeline.run(opt_input)
  @moonir.verify_function(optimised) catch {
    err =>
      raise DeckError(
        "verifier refused the optimised function: " + Show::to_string(err),
      )
  }
  let before_mod = @moonir.Module::new("before")
  before_mod.add_function(original)
  let deck_mod = @moonir.Module::new("deck")
  deck_mod.add_function(optimised)
  let eval_before : Result[Int32, String] = Ok(
    @moonir.eval_module_i32(before_mod, original.name, args[:]),
  ) catch {
    err => Err(Show::to_string(err))
  }
  let eval_after : Result[Int32, String] = Ok(
    @moonir.eval_module_i32(deck_mod, optimised.name, args[:]),
  ) catch {
    err => Err(Show::to_string(err))
  }
  let llvm = @moonir.emit_llvm_ir(deck_mod)
  let llvm_valid = @moonir.validate_llvm_ir(llvm)
  let wasm_res : Result[Bytes, String] = Ok(@moonir.emit_wasm(deck_mod)) catch {
    err => Err(Show::to_string(err))
  }
  let wasm_json = match wasm_res {
    Ok(bytes) => {
      let decoded : Result[@moonir.Module, String] = Ok(
        @moonir.decode_wasm(bytes[:]),
      ) catch {
        err => Err(Show::to_string(err))
      }
      match decoded {
        Ok(lifted) => {
          let round : Result[Int32, String] = Ok(
            @moonir.eval_module_i32(lifted, optimised.name, args[:]),
          ) catch {
            err => Err(Show::to_string(err))
          }
          let (value_text, round_ok) = match round {
            Ok(value) => (value.to_string(), true)
            Err(_) => ("null", false)
          }
          "{\"bytes\":" +
          bytes.length().to_string() +
          ",\"hex\":" +
          json_str(hex_of(bytes)) +
          ",\"roundtrip_ok\":" +
          json_bool(round_ok) +
          ",\"roundtrip_value\":" +
          value_text +
          "}"
        }
        Err(message) => "{\"error\":" + json_str(message) + "}"
      }
    }
    Err(message) => "{\"error\":" + json_str(message) + "}"
  }
  let regalloc = @moonir.allocate_registers(optimised, num_regs=8)
  let regalloc_valid = @moonir.verify_regalloc(optimised, regalloc, num_regs=8)
  let asm_text = @moonir.CodegenBackend::emit_assembly(
    @moonir.X64Backend::new(),
    optimised,
  )
  let (before_value, before_ok) = match eval_before {
    Ok(value) => (value.to_string(), true)
    Err(_) => ("null", false)
  }
  let (after_value, after_ok) = match eval_after {
    Ok(value) => (value.to_string(), true)
    Err(_) => ("null", false)
  }
  let same = match (eval_before, eval_after) {
    (Ok(a), Ok(b)) => a == b
    _ => false
  }
  let mut eval_message = ""
  match eval_before {
    Err(message) => eval_message += message
    Ok(_) => ()
  }
  match eval_after {
    Err(message) => eval_message += message
    Ok(_) => ()
  }
  let sb = StringBuilder()
  sb.write_string("{\"ok\":true")
  sb.write_string(",\"function\":")
  sb.write_string(json_str(original.name))
  sb.write_string(",\"args\":")
  sb.write_string(args_json(args))
  sb.write_string(",\"switches\":")
  sb.write_string(switches_json(switches))
  sb.write_string(",\"before\":")
  sb.write_string(cfg_json(original, param_names))
  sb.write_string(",\"after\":")
  sb.write_string(cfg_json(optimised, param_names))
  sb.write_string(",\"eval\":{\"before\":")
  sb.write_string(before_value)
  sb.write_string(",\"after\":")
  sb.write_string(after_value)
  sb.write_string(",\"ok\":")
  sb.write_string(json_bool(before_ok && after_ok))
  sb.write_string(",\"same\":")
  sb.write_string(json_bool(same))
  sb.write_string(",\"error\":")
  sb.write_string(json_str(eval_message))
  sb.write_string("},\"llvm\":")
  sb.write_string(json_str(llvm))
  sb.write_string(",\"llvm_valid\":")
  sb.write_string(json_bool(llvm_valid))
  sb.write_string(",\"wasm\":")
  sb.write_string(wasm_json)
  sb.write_string(",\"wasm_ok\":")
  sb.write_string(json_bool(!wasm_json.contains("\"error\"")))
  sb.write_string(",\"regalloc\":{\"regs\":8,\"verified\":")
  sb.write_string(json_bool(regalloc_valid))
  sb.write_string(",\"spilled\":")
  sb.write_string(args_json(regalloc.spilled))
  sb.write_string(",\"assigned\":[")
  let mut first = true
  for entry in regalloc.assigned {
    if !first {
      sb.write_string(",")
    }
    first = false
    sb.write_string("[" + entry.0.to_string() + "," + entry.1.to_string() + "]")
  }
  sb.write_string("],\"asm\":")
  sb.write_string(json_str(asm_text))
  sb.write_string("}}")
  sb.to_string()
}

///|
/// Run one deck through the selected passes and return every listing as JSON.
#export_name("moonir_run")
pub fn moonir_run(
  source : String,
  flags : String,
  args_text : String,
) -> String {
  run_deck(source, flags, args_text) catch {
    DeckError(message) => error_json(message)
  }
}
