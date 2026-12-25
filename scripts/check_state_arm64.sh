#!/usr/bin/env bash
# A failing check aborts; platform-specific skips are explicit.
set -euo pipefail
cd "$(dirname "$0")/.."
platform=$(uname -s)
arch=$(uname -m)
if [[ $arch == x86_64 || ( $platform == Darwin && $arch == arm64 ) ]]; then
 python3 compiler/tests/arm64/check_encoder.py
 for t in check_emitter check_ir check_select check_cfg check_liveness check_allocated check_abi check_optimizer check_nasm_oracles check_compiler_host check_external_calls check_typed_abi check_f32_abi check_aggregate_abi check_hfa_abi check_memory_abi check_param_memory check_vector_abi check_variadic_abi check_dynamic_va check_hva_abi check_abi_layout check_large_cfg_workspace check_atomic_bootstrap; do
   echo "=== $t ==="
   bash "compiler/tests/arm64/$t.sh"
 done
 python3 compiler/tests/arm64/check_neon.py
 python3 compiler/tests/arm64/check_neon_reductions.py
 python3 compiler/tests/arm64/check_ir_differential.py
 python3 compiler/tests/arm64/check_large_cfg.py
 python3 compiler/tests/arm64/check_scalar_ir.py
 python3 compiler/tests/arm64/check_effect_optimizer_native.py
 bash compiler/tests/arm64/check_optimizer_bridge.sh
 python3 compiler/tests/arm64/check_state_source_random.py
else
 echo 'SKIP: x86-64 machine-code emitter host unavailable'
fi
if [[ $platform == Darwin && $arch == arm64 ]]; then
 bash compiler/tests/arm64/check_native_cfg.sh
 bash compiler/tests/arm64/check_native_cfg_asm.sh
fi
bash compiler/tests/arm64/check_object_formats.sh
bash compiler/tests/arm64/check_direct_object.sh
python3 compiler/tests/arm64/check_elf_arm64_emu.py
bash compiler/tests/arm64/check_state_runtime.sh
bash compiler/tests/arm64/check_dense_neon.sh
echo 'PASS: available ARM64 State backend checks'
