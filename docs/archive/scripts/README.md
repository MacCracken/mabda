# Archived scripts — v3.0 bring-up diagnostics

These scripts lived in `scripts/` until 4.5.3. They are kept for the
post-mortem record of the native AMD bring-up, next to the outputs they
produced (`docs/archive/issues/session24/`, `session25/`, `session25b/`).
Nothing here runs today, and nothing should:

| Script | What it did | Why it is archived |
|---|---|---|
| `spike-ring-matrix.sh` | Session 23: swept `build/libdrm_store_spike` across ring / IP-instance pairs, capturing a devcoredump after each fault | Hangs the GPU by design (up to two MODE2 resets); reads devcoredump from `card0`; writes into `docs/issues/` |
| `session25-spike-devcd.sh` | Session 25: one `libdrm_store_spike_v3` shot with devcoredump capture, canaried by Mesa `cl_probe` | As above, and needs `build/shader/cl_probe`, whose source (`build/shader/cl_probe.c`) was never tracked |
| `session25b-spike-devcd.sh` | Session 25b: the second shot, with three IB-progress markers | As above |
| `capture-tdr.sh` | Ran `make test-native-render-e2e` to trigger a TDR and saved the devcoredump | The render path has not hung since the 2026-05-13 fix (`docs/archive/issues/2026-05-13-native-render-cezanne-tdr.md`) |

A GPU reset leaves register state that makes render gates falsely green until
the next reboot, so a hang-inducing diagnostic must never run on a box whose
gate results still matter. The Makefile's `gpu-baseline` target, which ran
`cl_probe` and both libdrm spikes, was removed in the same release: no rule
made its `build/shader/cl_probe` prerequisite. The libdrm spikes themselves
(`make test-libdrm-spike`, `make test-libdrm-store-spike`) are still in the
Makefile, outside every roll-up.
