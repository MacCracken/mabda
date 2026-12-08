# Render Graph Guide

> Written against mabda 4.5.3 / Cyrius 6.7.18. See
> [`usage.md`](usage.md) and
> [`../stdlib-integration.md`](../stdlib-integration.md) for the
> consumer-project setup. This guide covers
> [`src/render_graph.cyr`](../../src/render_graph.cyr) specifically.

## Why a render graph

Building a frame by hand — create encoder, open compute pass, set
pipeline, set bind group, dispatch, end pass, open render pass, bind
pipeline, draw, end pass, copy texture, finish encoder, submit — is a
lot of boilerplate that repeats across every consumer and every
variation. The render graph hides the repetition:

- **Declare nodes, not commands.** You say "this is a compute node
  with these inputs; that is a render node clearing this target; this
  is a copy from X to Y." The graph encodes everything into **one**
  command encoder and issues **one** queue submit.
- **Own transient resources.** The graph allocates ephemeral buffers
  and textures you only need for the duration of a submission and
  frees them when you release the graph. No explicit lifetime bookkeeping.
- **Backend-agnostic builder.** The graph is pure Cyrius and dispatches
  through the public mabda API, and its public builder surface is the
  same on every backend. It executes on two: wgpu-native (cross-vendor
  default) and native AMD (added alongside wgpu at v3.0, not as a
  replacement). Two executors sit under that surface: `rg_execute(g,
  device, queue)` is the wgpu single-submit path, and `rg_execute_mq(g,
  ctx)` is the ctx-taking, backend-routed path (real multi-queue on
  native AMD, single-submit-equivalent on wgpu). Native NVIDIA (added at
  v4.0) and Intel have no graph executor yet: `rg_build_ctx` and
  `rg_execute_mq` return `GPU_ERR_NOT_IMPLEMENTED` on their contexts
  (`test_rg_build_ctx_refusals` in `tests/tcyr/render.tcyr` pins it),
  and the NVIDIA executor is a v5.0 item in the roadmap.

## A three-node example

The pattern below mirrors [`programs/render_graph_e2e.cyr`](../../programs/render_graph_e2e.cyr):
compute writes into a storage buffer, a render node clears an
offscreen target to red, and a copy node reads the target back to host
memory. All three happen in a single `rg_execute` call.

```cyrius
# --- preparation: consumer owns these ---
var cp        = compute_pipeline_new(device, wgsl, "main", 1);
if (cp == 0) {
    # refused: gpu_last_error_message() says why, and for a WGSL error
    # gpu_shader_error_name(gpu_last_shader_error()) too
    return 1;
}
var bg        = wgpu_device_create_bind_group(device, bg_desc);
var rt        = texture_create_render_target_rgba8(device, 256, 256, "rt");
var rt_view   = texture_view_create_rgba8(rt, "rt-view");
var rpb       = rpb_pass_new();
rpb_pass_color(rpb, rt_view, red_color);
var read_buf  = wgpu_device_create_buffer(device, read_desc);

# --- build the graph ---
var g = rg_new();
rg_label(g, "frame-0");

var dims[12];
store32(&dims, 32); store32(&dims + 4, 1); store32(&dims + 8, 1);
rg_add_compute(g, cp, bg, &dims, "compute.double");

rg_add_render(g, rpb, 0, 0, "render.clear");

var cargs[72];
# ... pack WgpuCopyTexToBufArgs (src_texture=rt, dst_buffer=read_buf, ...)
rg_add_copy_tex_buf(g, &cargs);

# --- execute in one submission ---
rg_build(g, device);        # validates, allocates transients
rg_execute(g, device, queue);  # encode + submit
rg_release(g);              # free transients
```

That's the minimum. Everything below is elaboration.

## Node kinds

| Builder                   | Kind           | What it encodes                                                 |
|---------------------------|----------------|-----------------------------------------------------------------|
| `rg_add_compute`          | compute        | `begin_compute_pass → set_pipeline → set_bind_group → dispatch → end` |
| `rg_add_render`           | render         | `rpb_pass_begin → [set_pipeline + draw] → end`                  |
| `rg_add_copy_buf_buf`     | buffer copy    | `command_encoder_copy_buffer_to_buffer`                         |
| `rg_add_copy_tex_buf`     | texture copy   | `wgpu_command_encoder_copy_texture_to_buffer`                   |

Every `rg_add_*` returns a `node_id` (zero-indexed, unique per graph),
or -1 for a null graph or a built one (4.5.3, see below).
Keep it — you pass it to `rg_node_reads` / `rg_node_writes` below.

A render node's `draw_verts` is a u32 vertex count on the GPU: one
outside 0 .. 0xFFFFFFFF is refused when the graph executes (4.5.3; wgpu
drew 2^32 + 3 as 3 vertices). On wgpu the render node's pass is an
`rpb_pass_new` builder; `rpb_pass_begin` attaches its colour
attachments only, so a depth attachment recorded with `rpb_pass_depth`
is ignored.

## Transient resources

Buffers or textures the graph owns for one submission:

```cyrius
var r_buf = rg_add_transient_buffer(g, 4096, usage_flags, "scratch");
var r_tex = rg_add_transient_texture(g, 1024, 1024, WGPU_TEXTURE_FORMAT_RGBA8_UNORM, usage_flags, "frame");
```

`rg_add_transient_*` returns a `res_id`. The actual GPU handle is not
allocated until `rg_build(g, device)`; after that,
`rg_transient_handle(g, res_id)` and `rg_transient_view(g, res_id)`
(texture only) return the live wgpu handles. `rg_release(g)` frees
them.

Nodes are added before the build (every `rg_add_*` returns -1 on a
built graph), so a node that uses a transient is added with 0 where
the handle goes and is given the handle after the build (4.5.3):

- a **render** node: a pass builder whose colour attachment is
  `rg_transient_view(g, res_id)` (`rpb_pass_color`), given with
  `rg_node_set_pass(g, node, pass)`;
- a **compute** node: a bind group made over
  `rg_transient_handle(g, res_id)`, given with
  `rg_node_set_bind_group(g, node, bind_group)`;
- a **copy** node: its source and destination, given with
  `rg_node_set_copy(g, node, src, dst)`: a buffer copy's two buffers,
  or a texture copy's texture and buffer. The offsets, size and extent
  stay as added.

`rg_execute` refuses a render or copy node still holding 0, with the
reason in `gpu_last_error_message()`. A rebuild after `rg_release`
makes new transients, so give the nodes their handles again. On wgpu
`rg_release` zeroes a copy node's source or destination that names a
transient it releases, so a copy you miss is refused instead of
reaching wgpu with a released handle. Before 4.5.3 the adders took
nodes after the build, and a wgpu compute or copy node that used a
transient was added then: it ran after every other node, outside the
sort. Native AMD wires its transients the same way, except that its
compute bindings are arrays you fill; see below.

Since 4.5.3, `rg_build` with a device checks every transient before it
creates any: a buffer whose size is not positive, or whose usage has a
bit past `QUERY_RESOLVE` (0x200), returns `GPU_ERR_BUFFER`; a texture
side outside 1 .. 8192 returns `GPU_ERR_TEXTURE_DIMENSION` (wgpu's
descriptor takes a side as a u32, so a width of 0x100000040 made a
64-wide texture); and a texture usage bit past `RENDER_ATTACHMENT`
(0x10), the last of the five usages mabda names, returns
`GPU_ERR_TEXTURE`. That refuses webgpu.h's `TransientAttachment` (0x20)
and wgpu's native texture usage bits too: wgpu-native's texture create
aborts the process on a usage bit it cannot convert, so mabda refuses
every bit it does not support. The transients are created in the order
they were added, and each one's creates run in an error scope, so the
first one wgpu refuses (a buffer past
`maxBufferSize`, a texture usage of 0, a format and usage wgpu does not
pair) fails the build with the code the scope caught
(`GPU_ERR_VALIDATION`), not the execute: wgpu hands back a handle even
for a create it refuses, so the build used to succeed and the frame was
lost at `rg_execute`'s finish. `rg_build_ctx` also notes that code on an
error scope you opened on its context; a scope around a plain
`rg_build` pops 0, because the build's own scope takes wgpu's error. If
wgpu creates nothing for a transient, the build returns
`GPU_ERR_OUT_OF_MEMORY`. Each failure releases what the build made and
leaves the graph unbuilt, with the reason in `gpu_last_error_message()`.
`rg_build(g, 0)` (no device) creates and checks nothing.

The aliasing planner (shipped v3.4.3) is **OFF by default**
(`aliasing_flag` defaults to 0). When you enable it with
`rg_aliasing(g, 1)`, the build runs a greedy interval-coloring pass
that assigns disjoint-lifetime transients of the same kind a shared
byte offset into one backing block. The chosen offset is queryable via
`rg_transient_offset(g, res_id)` (0 until the planner has run on the
current build), the transient whose slot it took over
via `rg_transient_alias_of(g, res_id)`, and the block totals via
`rg_plan_aliasing_stats(g, out)`. Textures are sized by their format
(4.5.0; they were all sized as RGBA8).

What happens with the plan depends on the backend you build on with
`rg_build_ctx(g, ctx)` (4.5.0):

- **Native AMD:** the graph allocates its transients itself, in one GTT
  allocation (`rg_backing_bytes(g)`), and each transient is a view into
  it. `rg_transient_handle` gives a NativeBuf (buffers) or a
  NativeTexture (textures), and `rg_transient_target` gives a NativeRT
  for a texture with `WGPU_TEXTURE_USAGE_RENDER_ATTACHMENT`, so a node
  can render into a transient that a later node samples. With aliasing
  on, transients share bytes at the planner's offsets, and
  `rg_execute_mq` waits, before a node that reuses a slot, for every
  queue that used it. With aliasing off, every transient has its own
  bytes. Native transient textures are RGBA8, or RGBA8 sRGB if only
  sampled. The graph owns the views: release the graph, never a view.
- **wgpu:** one resource per transient, as with `rg_build`. wgpu's safe
  API has no placed or aliased resources, so the plan is advisory there:
  a consumer applies the offsets to its own sub-allocated store.
- **Native NVIDIA:** `rg_build_ctx` returns `GPU_ERR_NOT_IMPLEMENTED`
  and builds nothing (see "Multi-queue execution").

With aliasing on, the planner keeps two kinds of transient out of
shared bytes for the whole graph:
- an **input**, whose first user reads it, is planned from the first
  node, so fill it after the build and before `rg_execute_mq`;
- an **output**, whose last user writes it, is planned to the last node,
  so read it after `rg_execute_mq` returns.

Scratch that one node writes and a later one reads still shares bytes
with other scratch. `rg_transient_alias_of` tells you which transient
reuses which. Before every node that uses a reused transient,
`rg_execute_mq` waits for every queue that used its slot. Every submit,
in the graph or outside it, waits for the earlier submit that used its
command-stream slice before reusing the slice (4.5.3), so a long graph
needs no drain.

Node ids stay valid after the build: `rg_node_set_pass`,
`rg_node_set_bind_group`, `rg_node_set_copy`, `rg_node_queue_get` and
`rg_node_batch_idx` take the id `rg_add_*` returned. `rg_node_reads` /
`rg_node_writes` / `rg_node_queue` return 1 after the build, because
the dependencies are fixed then, and every `rg_add_*` returns -1
(4.5.3): add every node and transient before the build (or after
`rg_release`), and give a node a transient's handle after the build
with the three setters.
`rg_release` frees the backing, zeroes the views and unbuilds the graph.
A graph is bound to the context `rg_build_ctx` built it on.

On native, build the graph's nodes before its transients have views:
add render nodes with pass 0, call `rg_build_ctx`, create each pass from
`rg_transient_target`, and give it to the node with
`rg_node_set_pass(g, node, pass)`. Compute bindings are your own arrays,
so fill them from `rg_transient_handle` after the build. A texture
transient's view has the native AMD linear layout: its rows sit
`native_tex_row_pitch(view)` bytes apart, a multiple of 256 (4.5.3:
the texture unit and the colour buffer take 256-byte rows), so a kernel
that addresses one indexes rows at that pitch, and its slot in the
backing is that pitch times its height. Upload and read it with
`gpu_texture_write` / `gpu_texture_read`, which take tight rows. A buffer copy
over transients takes their views with `rg_node_set_copy`. On wgpu a
render node's pass is an `rpb_pass_new` builder, never a
`gpu_render_pass_begin` pass, and a render node still without one when
the graph executes is refused (4.5.3).

A sampling node binds its texture on its pass once
(`gpu_render_pass_bind_texture[_layer]`): the bind lasts for the pass, so
the graph samples again each time it executes. Until 4.5.3 native AMD
cleared the bind after each draw, and a graph executed a second time drew
its sampling nodes untextured with no error. A texture released while
bound (as `rg_release` zeroes a view) is refused at every later draw
(`GPU_ERR_TEXTURE`) until the pass is bound again.

## Reads and writes

After adding a node, declare which resources it reads and writes:

```cyrius
var n_compute = rg_add_compute(g, cp, bg, &dims, "compute");
rg_node_reads(g, n_compute, r_buf);   # input buffer
rg_node_writes(g, n_compute, r_tex);  # writes into frame texture
```

These declarations drive two things:

1. **Topological sort** at `rg_build` time. `rg_build` runs Kahn's
   algorithm, inferring a writer→reader edge for every pair where one
   node writes a resource another reads — **independent of insertion
   order** (order-independent toposort shipped v3.4.3). So:
   - A reader sorts after every writer of its resource, whatever the
     insertion order. A reader placed before its writer still sorts
     after it, and a node that overwrites a resource another node reads
     runs before that reader: you cannot read a resource's old value
     and then overwrite it in one graph. Write the new value to another
     resource.
   - One node may read and write a resource (an in-place pass). It
     sorts after the resource's other writers and before its other
     readers.
   - Two nodes that each write something the other reads are a cycle:
     two nodes that each read and write one resource, or an alternating
     pair (A reads r0 and writes r1, B reads r1 and writes r0). A longer
     loop through other nodes is one too. `rg_build` returns `1`, records
     no reason and leaves the graph unbuilt. Give each step its own
     resource (r0 → r1 → r2). v3.4.2 built such chains in insertion
     order; they have been cycles since v3.4.3.
   - Nodes with no edge between them keep Kahn's drain order, which is
     not always the insertion order: with A writing r0, B reading r0 and
     an independent C added after B, the order is A, C, B.

   `test_rg_build_edge_contract` and `test_rg_build_cycle_still_detected`
   in `tests/tcyr/render.tcyr` pin these rules.
2. **Alias planner input.** When `rg_aliasing(g, 1)` is enabled, each
   transient's `first_use` and `last_use` node positions are derived
   from these declarations, and the planner (see above) uses those
   lifetimes to compute shared-offset placement.

If you don't care about either, you can skip the declarations and the
graph executes nodes in insertion order with per-transient allocation.
That's what the three-node example above does.

## Execution semantics

`rg_execute(g, device, queue)` does exactly this:

1. Create one `WGPUCommandEncoder` labelled after `rg_label(g, ...)`.
2. Walk nodes in sorted order. Each node encodes directly into the
   encoder — no intermediate per-node encoders. A compute node with a
   zero workgroup count encodes nothing.
3. Finish the encoder, submit the single command buffer.
4. Return 0 on success, 1 on error (null device/queue, encoder
   create failure, unbuilt graph). Since 4.5.3 also for a node that
   cannot be encoded (a compute node whose pipeline is 0 or released or
   whose workgroup count is past 65535, a render node with no pass or a
   `draw_verts` outside 0 .. 0xFFFFFFFF, a copy whose source or
   destination is 0), which abandons the execute with nothing submitted,
   and for a command buffer wgpu refuses at finish. These two record
   the reason (`gpu_last_error_message()`); the three above record none.

A built graph with no nodes returns 0 at once. The command encoder is
released on every path, and each compute pass encoder after its end
(launcher slot 81; a launcher older than 4.3.1 keeps it). `rg_execute`
takes a wgpu device and queue: never pass it a native context's handles
(`rg_execute_mq` runs a native graph).

Consequences:

- **Cost scales with node count**, not with encoder count. Three
  nodes = one encoder + one submit, same as a hand-rolled
  equivalent.
- **No consumer-facing sync primitives.** On the wgpu path,
  wgpu-native handles texture layout transitions and memory barriers
  automatically. On native AMD, `rg_execute_mq` records a timeline
  wait before each node on every queue that ran a writer of what it
  reads, on another ring or its own (since 4.5.0), and on every queue
  that used a transient slot it reuses.
  Either way the graph exposes no semaphore/fence API to the consumer;
  if you need explicit sync objects, reach for the raw encoder API.
- **Render passes inside the graph open with `rpb_pass_begin`**, so
  every rule that applies to that call applies inside the graph: no
  null encoder, at least one color attachment, etc.

## When NOT to use the render graph

- Per-pass command buffers you need to submit independently (cross-
  queue, frame fencing, deferred submission). Use the raw encoder
  API — the graph bundles everything into one submit.
- Conditional or branching control flow. The graph is a linear DAG;
  loops and conditionals belong in the consumer's own frame driver.
- Single-pass workloads. The boilerplate of `rg_new` + `rg_add_*` +
  `rg_build` + `rg_execute` isn't worth it for one dispatch.

## Multi-queue execution

Cross-queue coordination shipped in v3.2.13–v3.2.14 (Phase R). Declare
per-node queue affinity with `rg_node_queue(g, node_id, kind)` and
execute with `rg_execute_mq(g, ctx)`:

- On **native AMD**, the scheduler runs nodes on distinct HW rings
  (GFX / COMPUTE / SDMA) ordered by in-CS timeline waits: before each
  node, a wait on every queue that ran a writer of what it reads.
  Copy nodes run on TRANSFER, the SDMA ring, which is the only ring the
  native copy takes. Each node's queue is stashed as the context's
  current queue while it dispatches; the stash you set with
  `gpu_ctx_set_current_queue` is yours again when `rg_execute_mq`
  returns (4.5.3; it was cleared to 0).
- On **wgpu** there is one device queue, so `rg_execute_mq` falls
  through to the single-submit path — serialized-equivalent, the
  identical command stream, with affinity honored as ordering only.
- On **native NVIDIA** and **Intel**, `rg_execute_mq` (like
  `rg_build_ctx`) returns `GPU_ERR_NOT_IMPLEMENTED`: there is no graph
  executor there yet (NVIDIA's is a v5.0 roadmap item).

Omitting affinity keeps each kind's default queue: compute on COMPUTE,
render on GRAPHICS, copy on TRANSFER (4.5.3; copy defaulted to
GRAPHICS, where native refused every copy, so a copy node needed an
explicit `rg_node_queue(g, node, QUEUE_KIND_TRANSFER)`). The waits keep
every dependency in order, as one queue would. The plain
`rg_execute(g, device, queue)` single-submit path is always available.

## Out of scope (current)

Roadmap material, not current behavior:

- Backing reuse on wgpu. Native AMD shares one allocation since 4.5.0
  (above); wgpu's safe API has no placed or aliased resources, so wgpu
  keeps one resource per transient.
- A native NVIDIA render-graph executor. `rg_build_ctx` and
  `rg_execute_mq` refuse an NVIDIA context today; the executor is
  scheduled for v5.0 (roadmap, "A native NVIDIA render-graph executor").
- Render-pass-across-nodes. Every render node opens and ends its
  own pass; there is no graph-level "shared render pass with N draws
  across N nodes" construct. That belongs in a higher-level
  frame authoring layer.

## Reference

- Module source: [`src/render_graph.cyr`](../../src/render_graph.cyr)
- Regression tests: [`tests/tcyr/render.tcyr`](../../tests/tcyr/render.tcyr)
  (search for `test_rg_*`)
- GPU integration programs:
  [`programs/render_graph_e2e.cyr`](../../programs/render_graph_e2e.cyr) (wgpu)
  and [`programs/native_render_graph_mq_e2e.cyr`](../../programs/native_render_graph_mq_e2e.cyr)
  (native multi-queue, HW-verified on Cezanne).
- `make test-render-graph-e2e` runs the integration against a live
  wgpu-native + Vulkan driver.
