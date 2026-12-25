import struct, subprocess, tempfile
from pathlib import Path
ROOT = Path(__file__).resolve().parents[3]
EXPECTED = [0xD503201F,0xD2800540,0xF2A00020,0xAA0003E1,0x8B010002,0xCB010043,0x9B037C44,0x9AC30885,0xEB01001F,0xF9400420,0xF9000420,0x14000002,0x17FFFFFF,0x54000040,0x94000002,0xD65F03C0]
with tempfile.TemporaryDirectory() as d:
    out = Path(d)/"encoder.bin"
    subprocess.run(["nasm","-f","bin","compiler/tests/arm64/encoder.asm","-o",str(out)],cwd=ROOT,check=True)
    data=out.read_bytes()
    assert len(data)==4*len(EXPECTED), "Unexpected code size"
    actual=struct.unpack("<"+"I"*len(EXPECTED),data)
    for i,(a,e) in enumerate(zip(actual,EXPECTED)):
        assert a==e, f"Instruction {i}: {a:08x} != {e:08x}"
    print(f"Passed {len(EXPECTED)}/{len(EXPECTED)}")
