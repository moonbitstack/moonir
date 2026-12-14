import json
import shutil
import subprocess

# Reference Wasm module for (fn add_mul(a: i32, b: i32) -> i32 { (a + b) * 2 }):
# Magic + version: 00 61 73 6d 01 00 00 00
# Type section (1): 1 type: func (i32, i32) -> i32  => 01 07 01 60 02 7f 7f 01 7f
# Function section (3): 1 func of type 0          => 03 02 01 00
# Export section (7): export "add_mul" func 0     => 07 0b 01 07 6164645f6d756c 00 00
# Code section (10): 1 body: 0 locals, local.get 0, local.get 1, i32.add, i32.const 2, i32.mul, end
body = bytes([0x00, 0x20, 0x00, 0x20, 0x01, 0x6a, 0x41, 0x02, 0x6c, 0x0b])
wasm = bytes([
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    0x01, 0x07, 0x01, 0x60, 0x02, 0x7f, 0x7f, 0x01, 0x7f,
    0x03, 0x02, 0x01, 0x00,
    0x07, 0x0b, 0x01, 0x07, *b"add_mul", 0x00, 0x00,
    0x0a, len(body) + 2, 0x01, len(body), *body
])

node_res = None
if shutil.which("node"):
    js = (
        f"const b=Buffer.from('{wasm.hex()}','hex');"
        "const valid=WebAssembly.validate(b);"
        "const m=new WebAssembly.Module(b);"
        "const inst=new WebAssembly.Instance(m);"
        "console.log(JSON.stringify({valid, out: inst.exports.add_mul(3, 4)}));"
    )
    out = subprocess.check_output(["node", "-e", js], text=True).strip()
    node_res = json.loads(out)

print(json.dumps({
    "wasm_hex": wasm.hex(),
    "wasm_len": len(wasm),
    "node_wasm": node_res,
}, indent=2))
