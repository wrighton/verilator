// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  logic [7:0] x = 0;
endinterface

class Cls;
  logic [7:0] x = 0;
endclass

class Outer;
  Cls inner = new;
endclass

typedef struct {
  Cls h;
  int k;
} hstruct_t;

module t;
  logic clk = 0;
  ifc i0 ();
  ifc i1 ();
  Cls o0, o1;

  // Handles only written, then used to write a member of the object they select (IEEE
  // 1800-2023 8.4, 25.9), which reads, not writes, the handle
  virtual ifc vu[2];
  virtual ifc vq[$];
  virtual ifc vd[];
  virtual ifc va[int];
  virtual ifc vn[2];
  virtual ifc vl[2];
  Cls c;
  Cls cu[2];
  hstruct_t sa[2];
  Outer n;
  Outer on = new;
  Cls cc;  // Assigned by combinational logic
  always @* cc = o0;

  bit go = 0;
  int idx = 0;
  // Each in its own process, so one kept process does not keep another's assignments
  always @(go) begin
    vu[0] = i0;
    vu[1] = i1;
  end
  always @(go) vq = '{i0, i1};
  always @(go) vd = '{i0, i1};
  always @(go) begin
    va[0] = i0;
    va[1] = i1;
  end
  always @(go) begin
    vn[0] = i0;
    vn[1] = i1;
  end
  always @(go) begin
    vl[0] = i0;
    vl[1] = i1;
  end
  always @(go) c = o1;
  always @(go) begin
    cu[0] = o0;
    cu[1] = o1;
  end
  always @(go) begin
    sa[0].h = o0;
    sa[1].h = o1;
  end
  always @(go) n = on;

  // A handle assigned by a nonblocking assignment, its member written by blocking ones
  Cls hn;
  logic en = 0;
  always @(posedge clk) hn <= o1;
  always @* if (en) hn.x = 8'hcc;

  // Reading a member through a handle is not moved past a member write through it
  Cls hm = new;
  logic [7:0] mirror;
  always_comb mirror = hm.x;
  function automatic logic [7:0] capture(bit recurse);
    if (recurse) return capture(0);
    return mirror;
  endfunction
  logic [7:0] q;
  always @(posedge clk) begin
    hm.x = 8'h01;
    q <= capture(clk);
  end
  final begin
    hm.x = 8'h02;
    `checkh(mirror, 8'h01);
  end

  initial begin
    #1 o0 = new;
    o1 = new;
    go = 1;
    #1 idx = 1;
    vu[idx].x = 8'h11;
    `checkh(i1.x, 8'h11);
    vq[idx].x = 8'h22;
    `checkh(i1.x, 8'h22);
    vd[idx].x = 8'h33;
    `checkh(i1.x, 8'h33);
    va[idx].x = 8'h44;
    `checkh(i1.x, 8'h44);
    // The handle is selected when the assignment is made
    vn[idx].x <= 8'h55;
    idx = 0;
    #1 `checkh(i1.x, 8'h55);
    `checkh(i0.x, 8'h00);
    for (int k = 0; k <= idx; ++k) vl[k].x = 8'h66;
    `checkh(i0.x, 8'h66);
    idx = 1;
    c.x = 8'h77;
    `checkh(o1.x, 8'h77);
    cu[idx].x = 8'h88;
    `checkh(o1.x, 8'h88);
    sa[idx].h.x = 8'h99;
    `checkh(o1.x, 8'h99);
    `checkh(o0.x, 8'h00);
    n.inner.x = 8'hbb;
    `checkh(on.inner.x, 8'hbb);
    cc.x = 8'haa;
    `checkh(o0.x, 8'haa);
    clk = 1;
    #1 `checkh(q, 8'h00);
    en = 1;
    #1 `checkh(o1.x, 8'hcc);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
