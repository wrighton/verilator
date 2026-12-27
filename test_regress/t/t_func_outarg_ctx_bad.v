// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Functions with output, inout or ref arguments called outside procedural
// statements or in event expressions (IEEE 1800-2023 13.4)

module sub (
    input int a
);
endmodule

class Cls;
  int a;
  rand int r;
  function automatic int f(output int o = a);
    o = 1;
    return 2;
  endfunction
  constraint c {r == f();}  // BAD: with the output omitted
endclass

module t;
  int x, y, z;

  function automatic int fout(output int o);
    o = 1;
    return 2;
  endfunction
  function automatic int finout(inout int o);
    return o;
  endfunction
  function automatic int fref(ref int r);
    return r;
  endfunction
  // Legal in all these contexts
  function automatic int fconstref(const ref int r, input int i);
    return r + i;
  endfunction

  assign x = fout(y);  // BAD
  wire [31:0] w = finout(y);  // BAD
  assign z = fconstref(y, 1);
  function automatic int fdefault(output int o = y);
    o = 1;
    return 2;
  endfunction
  wire [31:0] wd = fdefault();  // BAD: also with the output omitted

  sub u (.a(fref(y)));  // BAD

  // verilator lint_off IEEEMAYDEPRECATE
  initial begin
    @(fout(y));  // BAD
    assign x = finout(z);  // BAD
    force z = fref(y);  // BAD
    x = fout(y);
  end
  // verilator lint_on IEEEMAYDEPRECATE

  always @(posedge fref(y)) z = 1;  // BAD

  int q[$], s;
  assign s = q.sum with (item + fout(x));  // BAD

  logic clk;
  assert property (@(posedge clk) fdefault() == 2);  // BAD: with the output omitted
  sequence s_omit;
    fdefault() == 2;  // BAD: with the output omitted
  endsequence
  assert property (@(posedge clk) s_omit);

  initial void'(std::randomize(z) with {z == fdefault();});  // BAD: with the output omitted
  Cls cobj = new;
  initial void'(cobj.randomize() with {r == fdefault();});  // BAD: with the output omitted

  covergroup cg;
    coverpoint fdefault();  // BAD: with the output omitted
  endgroup

endmodule
