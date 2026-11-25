// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface drv_if (
    input logic clk,
    input logic a
);
  // A port not coerced, as connected to a hierarchical reference
  // verilator lint_off ASSIGNIN
  clocking cb @(posedge clk);
    output a;
  endclocking
  // verilator lint_on ASSIGNIN
endinterface

module sub (
    output logic r,
    input logic a,
    input logic clk
);
  always_ff @(posedge clk) begin
    r <= 1'b0;
    if (a) r <= 1'b1;
  end
endmodule

module wrap (
    output logic r,
    input logic a,
    input logic clk
);
  sub u_d (.*);
endmodule

// Drives the input of the instance it is bound into, through a clocking block
module drv;
  drv_if d (
      .clk(sub.clk),
      .a(sub.a)
  );
  initial begin
    @(posedge sub.clk);
    d.cb.a <= 1'b1;
  end
endmodule

bind sub drv u_drv ();

// Drives only z, which drives nothing, written in different ways
module zstub #(
    parameter int KIND = 0
) (
    output logic a
);
  if (KIND == 0) begin : g_bit
    assign a = 1'bz;
  end else if (KIND == 1) begin : g_rep
    assign a = {$bits(a){1'bz}};
  end else if (KIND == 2) begin : g_cat
    assign a = {1'bz};
  end else begin : g_fill
    assign a = 'z;
  end
endmodule

// Output only driven by z, through one and two levels of output ports
module zrelay (
    output logic a
);
  zstub u_s (.a);
endmodule

module zrelay2 (
    output wire a
);
  zrelay u_r (.a);
endmodule

// Bound drivers of separate bits of one net, through chains of different depth
module bsub (
    output logic r,
    input logic a,
    input logic clk
);
  always_ff @(posedge clk) begin
    r <= 1'b0;
    if (a) r <= 1'b1;
  end
endmodule

module bdrv;
  drv_if d (
      .clk(bsub.clk),
      .a(bsub.a)
  );
  initial begin
    @(posedge bsub.clk);
    d.cb.a <= 1'b1;
  end
endmodule

bind bsub bdrv u_bdrv ();

module brelay (
    output logic r,
    input logic a,
    input logic clk
);
  bsub u_hi (.*);
endmodule

module bwrap (
    input logic clk,
    input logic [1:0] a,
    output logic [1:0] r
);
  bsub u_lo (
      .clk,
      .a(a[0]),
      .r(r[0])
  );
  brelay u_r (
      .clk,
      .a(a[1]),
      .r(r[1])
  );
endmodule

// Bound drivers of the same bits of one net, at the same and at different depths, whose
// drive is unsupported; only that they build is checked
module ssub (
    output logic r,
    input logic a,
    input logic clk
);
  always_ff @(posedge clk) begin
    r <= 1'b0;
    if (a) r <= 1'b1;
  end
endmodule

module sdrv;
  drv_if d (
      .clk(ssub.clk),
      .a(ssub.a)
  );
  initial begin
    @(posedge ssub.clk);
    d.cb.a <= 1'b1;
  end
endmodule

bind ssub sdrv u_sdrv ();

module swrap (
    output logic r,
    input logic a,
    input logic clk
);
  ssub u_d (.*);
endmodule

// A port connected to a concatenation drives each net in it from its bits
interface cat_if (
    input logic clk,
    input logic [15:0] d
);
  // verilator lint_off ASSIGNIN
  clocking cb @(posedge clk);
    output d;
  endclocking
  // verilator lint_on ASSIGNIN
endinterface

module csub (
    input logic clk,
    input logic [3:0] md,
    input logic [6:0] pkt,
    input logic [7:0] w,
    output logic [15:0] got
);
  always_ff @(posedge clk) got <= {md, pkt, w[6:2]};
endmodule

module cdrv;
  cat_if c (
      .clk(csub.clk),
      .d({csub.md, csub.pkt, csub.w[6:2]})
  );
  initial begin
    @(posedge csub.clk);
    c.cb.d <= 16'ha5c3;
  end
endmodule

bind csub cdrv u_cdrv ();

// A concatenation with a part that is not a net drives none of it
module ksub (
    input logic clk,
    input logic [3:0] md
);
endmodule

module kdrv;
  cat_if c (
      .clk(ksub.clk),
      .d({ksub.md, 12'h0})
  );
  initial begin
    @(posedge ksub.clk);
    c.cb.d <= 16'ha5c3;
  end
endmodule

bind ksub kdrv u_kdrv ();

module t;
  localparam realtime HALF = 5ns;
  logic clk = 1'b0;
  // Otherwise undriven nets the bound drivers drive, through the ports connected to them
  wire a;
  wire mv;
  logic r;
  logic r_m;
  wire [1:0] bv;
  logic [1:0] r_b;
  bwrap u_b (
      .clk,
      .a(bv),
      .r(r_b)
  );
  sub u (.*);
  wire zv;
  logic r_z;
  zstub u_zs (.a(zv));
  sub u_z (
      .clk,
      .a(zv),
      .r(r_z)
  );
  // Other forms of z
  wire [2:0] zkv;
  logic [2:0] r_zk;
  for (genvar k = 1; k <= 3; ++k) begin : g_zk
    zstub #(.KIND(k)) u_zs (.a(zkv[k-1]));
    sub u_z (
        .clk,
        .a(zkv[k-1]),
        .r(r_zk[k-1])
    );
  end
  wire zrv;
  wire zrv2;
  logic r_zr;
  logic r_zr2;
  zrelay u_zr (.a(zrv));
  sub u_zrd (
      .clk,
      .a(zrv),
      .r(r_zr)
  );
  zrelay2 u_zr2 (.a(zrv2));
  sub u_zrd2 (
      .clk,
      .a(zrv2),
      .r(r_zr2)
  );
  wire sw;
  logic [3:0] r_s;
  ssub u_s1 (
      .clk,
      .a(sw),
      .r(r_s[0])
  );
  ssub u_s2 (
      .clk,
      .a(sw),
      .r(r_s[1])
  );
  swrap u_sm1 (
      .clk,
      .a(sw),
      .r(r_s[2])
  );
  swrap u_sm2 (
      .clk,
      .a(sw),
      .r(r_s[3])
  );
  wrap u_m (
      .clk,
      .a(mv),
      .r(r_m)
  );
  wire [3:0] cmd;
  wire [6:0] cpkt;
  wire [7:0] cw;
  logic [15:0] cgot;
  assign cmd = {$bits(cmd) {1'bz}};
  assign cpkt = {$bits(cpkt) {1'bz}};
  wire [3:0] kmd;
  ksub u_k (
      .clk,
      .md(kmd)
  );
  csub u_c (
      .clk,
      .md(cmd),
      .pkt(cpkt),
      .w(cw),
      .got(cgot)
  );
  initial begin
    repeat (8) #HALF clk = ~clk;
    `checkh(r, 1'b1);
    `checkh(a, 1'b1);
    `checkh(r_m, 1'b1);
    `checkh(mv, 1'b1);
    `checkh(r_z, 1'b1);
    `checkh(zv, 1'b1);
    `checkh(r_zk, 3'b111);
    `checkh(zkv, 3'b111);
    `checkh(r_zr, 1'b1);
    `checkh(zrv, 1'b1);
    `checkh(r_zr2, 1'b1);
    `checkh(zrv2, 1'b1);
    `checkh(r_b, 2'b11);
    `checkh(bv, 2'b11);
    `checkh(cgot, 16'ha5c3);
    `checkh(kmd === 4'ha, 1'b0);
    `checkh(cmd, 4'ha);
    `checkh(cpkt, 7'h2e);
    `checkh(cw[6:2], 5'h03);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
