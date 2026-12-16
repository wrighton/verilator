// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// $countbits with a 'z control counts the bits of a net that are z (IEEE 1800-2023 20.9), as
// resolved from its drivers (6.6.1)

module r_bit (
    input bit [6:0] d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_pull (
    inout wire [6:0] p
);
  pullup (p[1]);
endmodule

module t (
    input clk,
    output wire [6:0] o,
    output logic [3:0] ol
);
  int cyc = 0;
  logic [6:0] raw = 7'h11;
  logic en = 1'b0;
  logic pen = 1'b0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    raw <= raw * 7'd5 + 7'd3;
    en <= cyc[0];
    pen <= cyc[1];
  end

  // Driven, all z and partly z nets, and nets with pulls
  wire [6:0] a = raw;
  wire [6:0] b = en ? raw : 'z;
  wire [6:0] c;
  assign c[3:0] = raw[3:0];
  assign c[6:4] = en ? raw[6:4] : 3'bzzz;
  wire [69:0] w = {en ? raw : 7'bz, 63'h7fff_0000_ffff_0000};
  tri1 [6:0] p1 = en ? raw : 'z;
  wire [6:0] pd = en ? raw : 'z;
  wire [6:0] pc = en ? raw : 'z;
  r_pull rpc (pc);
  always @(posedge clk) begin
    `checkd($countbits(a, 1'bz), 0);
    `checkd($countbits(b, 1'bz), en ? 0 : 7);
    `checkd($countbits(c, 1'bz), en ? 0 : 3);
    `checkd($countbits(w, 1'bz), en ? 0 : 7);
    `checkd($countbits(p1, 1'bz), 0);
    `checkd($countbits(pd, 1'bz), en ? 0 : 6);
    `checkd($countbits(c, 1'b1, 1'bz), $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 3));
    `checkd($countbits(c, 1'bz, 1'b0), 7 - $countones(c[3:0]) - (en ? $countones(raw[6:4]) : 0));
    `checkd($countbits(raw, 1'bz, en), en ? $countones(raw) : 7 - $countones(raw));
    `checkd($countbits(c, 1'bz, 1'bx), en ? 0 : 3);
    `checkd($countbits(c, 1'bz, 2'bz0, 1'b1), 7);
    `checkd($countbits(c, 2'b0z), en ? 0 : 3);
    `checkd($countbits(c, 1'bz, 1'b0, en), en ? 7 : 7 - $countones(c[3:0]));
    `checkd($countbits(c, 1'bz, en), en ? $countones(raw) : 7 - $countones(c[3:0]));
    `checkd($countbits(c, pen, 1'bz, en), (en ? 0 : 3)
            + (pen || en ? $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 0) : 0)
            + (!pen || !en ? 4 - $countones(c[3:0]) + (en ? 3 - $countones(raw[6:4]) : 0) : 0));
    `checkd($countbits(c, 1'bz, 2'bx0, 1'b1), 7);
    `checkd($countbits(raw, 2'bx0), 7 - $countones(raw));
    `checkd($countbits(raw, 2'bx1, 2'b1x), $countones(raw));
    `checkd($countbits(pc, 1'bz), en ? 0 : 6);
  end

  pulldown (pd[0]);

  // A two-state value has no z or x bits, also counted in a function
  function automatic int ones_and_z(bit [6:0] v);
    return $countbits(v, 2'bxz, 1'b1);
  endfunction
  int xonly;
  always_comb xonly = $countbits(raw, 1'bx, 3'b01x);
  always @(posedge clk) begin
    `checkd(ones_and_z(raw), $countones(raw));
    `checkd(xonly, 0);
  end

  // A control with a side effect, beside a constant one control, is evaluated once
  int calls = 0;
  function automatic logic ctl_once();
    ++calls;
    return 1'b1;
  endfunction
  always @(posedge clk) begin
    if (cyc == 3) begin
      // verilator lint_off SIDEEFFECT
      `checkd($countbits(c, 1'b1, ctl_once(), 1'bz), $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 3));
      // verilator lint_on SIDEEFFECT
      `checkd(calls, 1);
      // verilator lint_off SIDEEFFECT
      `checkd($countbits(c, ctl_once(), 1'b1, 1'bz), $countones(c[3:0]) + (en ? $countones(raw[6:4]) : 3));
      // verilator lint_on SIDEEFFECT
      `checkd(calls, 2);
    end
  end

  // Top-level ports, and a two-state variable and port
  assign o = raw;
  assign ol = raw[3:0];
  bit [6:0] bv;
  always_comb bv = en ? raw : 'z;
  r_bit rbit (b);
  always @(posedge clk) begin
    `checkd($countbits(clk, 1'bz), 0);
    `checkd($countbits(o, 1'bz), 0);
    `checkd($countbits(ol, 1'bz), 0);
    `checkd($countbits(bv, 1'bz), 0);
    `checkd(rbit.m, 0);
    `checkd($countbits(raw, 1'bz), 0);
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
