// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port: a force of another interface's net to the value of the
// module's own port has the drive state of the net the port connects, not of what the module
// drives; and interfaces in the turns of a generate loop each have their own

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

interface pad_if (
    inout wire [4:0] p
);
endinterface

interface tap_if;
  wire [4:0] a;
endinterface

module relay (
    inout wire [4:0] x
);
  tap_if from ();
  tap_if to ();
  logic [4:0] own = 5'h1d;
  logic drive = 0;
  assign from.a = own;
  assign x = drive ? 5'h06 : 'z;
  bit pass = 1;
  assign to.a = pass ? from.a : 'z;
  bit take = 0;
  always @(take) begin
    if (take) force from.a = x;
    else release from.a;
  end
endmodule

module t;
  logic on = 1;
  logic [4:0] value = 5'h05;
  wire [4:0] n;
  assign n = on ? value : 'z;
  pad_if pad (.p(n));
  wire [4:0] other;
  pad_if pad_other (.p(other));
  relay relay_i (.x(n));

  for (genvar i = 0; i < 3; ++i) begin : gen_tap
    tap_if tap ();
    assign tap.a = i == 1 ? n : other;
  end
  logic is_zero;
  always_comb is_zero = gen_tap[1].tap.a === 5'h00;

  initial begin
    #1;
    `checkh(relay_i.to.a, 5'h1d);
    relay_i.take = 1;
    #1;
    `checkh(relay_i.from.a, 5'h05);
    `checkh(relay_i.to.a, 5'h05);
    value = 5'h12;
    #1;
    `checkh(relay_i.to.a, 5'h12);
    relay_i.take = 0;
    #1;
    `checkh(relay_i.to.a, 5'h1d);
    `checkh(is_zero, 1'b0);
    value = 5'h00;
    #1;
    `checkh(is_zero, 1'b1);
    `checkh(gen_tap[1].tap.a, 5'h00);
    `checkh(gen_tap[2].tap.a, 5'bz);
    on = 0;
    #1;
    `checkh(is_zero, 1'b0);
    `checkh(gen_tap[1].tap.a, 5'bz);
    force pad.p = 5'h00;
    #1;
    `checkh(is_zero, 1'b1);
    release pad.p;
    #1;
    `checkh(is_zero, 1'b0);
    force pad_other.p = 5'h0b;
    #1;
    `checkh(gen_tap[0].tap.a, 5'h0b);
    `checkh(gen_tap[1].tap.a, 5'bz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
