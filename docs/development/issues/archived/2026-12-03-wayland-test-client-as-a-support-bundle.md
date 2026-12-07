# Request: ship the MB5 e2e program's Wayland client as a test and example support bundle — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.1** (2026-12-03). The client is `src/wlclient.cyr`,
shipped as `dist/mabda-wlclient.cyr` (`[lib.wlclient]`, `cyrius distlib wlclient`), outside the
core. It has window records, not the single window sketched below, so one connection holds
several windows (4.5.1's L39 check opens three): `wlc_connect`, `wlc_display`, `wlc_window_new`,
`wlc_window_surface`, `wlc_window_size`, `wlc_window_closed`, `wlc_pump`, `wlc_window_destroy`,
`wlc_disconnect`, `wlc_reason`. `programs/surface_wayland_e2e.cyr` includes it: one copy, tested
where it ships. CPU: `tests/tcyr/wlclient.tcyr` (the xdg-shell tables against xdg-shell.xml, the
GNU-hash lookup on the vDSO, the listeners and requests through a fake marshal). Hardware:
`make test-surface-wayland-e2e` passed 20 of 20 under Hyprland on the Cezanne, three windows on
one connection (`build/logs/surface_wayland_e2e-20261203-214105.log`; CHANGELOG 4.5.1, Verified).
**Filed:** 2026-12-03, from soorat's Cyrius port, M9 (`soorat/docs/adr/0003-correctness-is-the-oracle.md` #7's M9
decision; ledger row L36).
**Placement:** a support bundle outside mabda's core, for example a `[lib.wlclient]` profile written to
`dist/mabda-wlclient.cyr`. It would be built from the client half of `programs/surface_wayland_e2e.cyr`
(`_lib_base`, `_elf_sym`, `_build_xdg`, `_marshal`, the listeners, `_open_window`, `_pump`), which `make
test-surface-wayland-e2e` verified on hardware at 4.3.1.
**Severity:** **Medium** for soorat: its M9 end-to-end test and its ported example wait for it.
**Affects:** mabda 4.5.0 (`506c2cf`).

## Summary

soorat 2.0 owns no window (its D5): the application opens one and hands mabda the `wl_display` and `wl_surface`
(`gpu_surface_create_wayland`). soorat's M9 still has to show the path working end to end:
- `Window::new_with_gpu`'s port configures a surface, acquires a frame, draws, presents, and reads the frame back;
- Rust 1.2.0's `examples/basic.rs` presents a 5 × 5 sprite grid to a window.

Both need a Wayland client. The only one in Cyrius that has been verified on hardware is the one inside mabda's MB5 e2e
program:
- libwayland-client reached through the loaded libc's `dlopen` and `dlsym`;
- the xdg-shell tables built as wayland-scanner would;
- an xdg_toplevel configured, and the event pump.

Every other copy (puka, cyrius-doom, jalwa, thoth) is an application's own. soorat's maintainer chose to take this one
from mabda rather than write a fifth copy into soorat's tests.

## The request

A bundle a consumer's test or example includes beside `dist/mabda.cyr`, and not part of the core bundle (mabda's
consumers still own their windows):

```cyrius
# Opens an xdg_toplevel window titled `title`, asking for `width` x `height`. Returns 1 when it is configured; 0 when
# there is nothing to test against (no libwayland-client, or no compositor: WAYLAND_DISPLAY unset or unreachable), so
# the caller can print SKIP; -1 on a protocol failure (no wl_compositor or xdg_wm_base global, never configured).
fn wlc_open(title, width, height): i64
fn wlc_display(): i64            # the wl_display*, for gpu_surface_create_wayland
fn wlc_surface(): i64            # the wl_surface*
fn wlc_pump(): i64               # dispatch pending events and flush; 1 once the compositor asked to close
fn wlc_size(out_w, out_h): i64   # the last toplevel configure's size (0 x 0 when the compositor leaves it to us)
fn wlc_close(): i64              # destroy the window and disconnect
```

The e2e program would then include the bundle as well, so the client has one copy, tested where it ships.

## Close

soorat's `tests/gpu_surface_e2e.cyr` and its ported example include the bundle, and its ledger row L36 closes.
