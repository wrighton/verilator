// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Forces of ports other than inout ports read through a select whose index has a side effect

module sel_side (
    input wire [6:0] p,
    input logic [1:0] i,
    output wire f
);
  logic [1:0] last;
  function automatic int pick(input logic [1:0] x);
    last = x;
    return int'(x);
  endfunction
  assign f = p[pick(i)];
  task force_in(input logic [6:0] v);
    force p = v;
  endtask
  task release_in();
    release p;
  endtask
endmodule

// An output port, driven in its module, read there through such a select
module sel_out (
    output wire [6:0] q,
    input logic [1:0] i,
    output wire f
);
  logic [6:0] q0 = 7'b1011010;
  assign q = q0;
  logic [1:0] last;
  function automatic int pick(input logic [1:0] x);
    last = x;
    return int'(x);
  endfunction
  assign f = q[pick(i)];
endmodule

module t;
  // An instance on a net of a variable
  logic [1:0] di = 2'd1;
  logic [6:0] dw0 = 7'b1011010;
  wire [6:0] dw = dw0;
  wire df;
  sel_side d (
      .p(dw),
      .i(di),
      .f(df)
  );

  // Two instances on different bits of a net driven to z in some bits
  logic zen = 1'b1;
  logic [1:0] ai = 2'd1;
  logic [1:0] bi = 2'd2;
  wire [13:0] zw;
  assign zw = zen ? 14'b0110101_1011010 : 14'bz10z0zz_zzz0z1z;
  wire af, bf;
  sel_side a (
      .p(zw[6:0]),
      .i(ai),
      .f(af)
  );
  sel_side b (
      .p(zw[13:7]),
      .i(bi),
      .f(bf)
  );

  logic [1:0] oi = 2'd1;
  wire [6:0] oq;
  wire of;
  sel_out o (
      .q(oq),
      .i(oi),
      .f(of)
  );

  logic [6:0] fv = 7'h55;

  initial begin
    #1;
    `checkh({df, af, bf, of}, 4'b1111);
    // Test: a constant force
    force d.p = 7'h25;
    #1;
    `checkh(df, 1'b0);
    di = 2'd2;
    #1;
    `checkh(df, 1'b1);
    release d.p;
    #1;
    `checkh(df, 1'b0);
    // Test: a variable force
    force d.p = fv;
    #1;
    `checkh(df, 1'b1);
    fv = 7'h2a;
    #1;
    `checkh(df, 1'b0);
    release d.p;
    dw0 = 7'b0000100;
    #1;
    `checkh(df, 1'b1);
    // Test: z in the bits read
    zen = 1'b0;
    #1;
    `checkh(af, 1'b1);
    `checkh(bf, 1'b0);
    ai = 2'd0;
    #1;
    `checkh(af === 1'bz, 1'b1);
    // Test: a force of one instance only
    force a.p = 7'h25;
    #1;
    `checkh(af, 1'b1);
    `checkh(bf, 1'b0);
    ai = 2'd1;
    bi = 2'd3;
    #1;
    `checkh(af, 1'b0);
    `checkh(bf === 1'bz, 1'b1);
    // Test: a force from inside the module of the other instance
    b.force_in(7'h7f);
    #1;
    `checkh(af, 1'b0);
    `checkh(bf, 1'b1);
    release a.p;
    #1;
    `checkh(af, 1'b1);
    b.release_in();
    bi = 2'd2;
    #1;
    `checkh(bf, 1'b0);
    zen = 1'b1;
    #1;
    `checkh({af, bf}, 2'b11);
    // Test: a force of an output port read through the select in its module
    force o.q = 7'h25;
    #1;
    `checkh(of, 1'b0);
    `checkh(oq, 7'h25);
    oi = 2'd2;
    #1;
    `checkh(of, 1'b1);
    release o.q;
    #1;
    `checkh(of, 1'b0);
    `checkh(oq, 7'b1011010);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
