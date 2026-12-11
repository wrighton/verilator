// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Methods of the same name in many classes, each called from its own sensitivity, directly and
// through a handle of the base class

class Base;
  virtual function bit odd(int v);
    return v[0];
  endfunction
endclass

class Spec #(
    int I = 0
) extends Base;
  virtual function bit odd(int v);
    return 1'(I + v);
  endfunction
endclass

module t #(
    parameter int Size = 4
) (
    input clk
);
  int cyc = 0;
  int hits[Size];
  int based_hits[Size];
  for (genvar i = 0; i < Size; ++i) begin : gen_sense
    Spec #(i) sense = new;
    Base based;
    initial based = sense;
    // verilator lint_off SIDEEFFECT
    always @(posedge clk iff sense.odd(0))++hits[i];
    always @(posedge clk iff based != null && based.odd(1))++based_hits[i];
    // verilator lint_on SIDEEFFECT
  end

  always @(posedge clk) begin
    ++cyc;
    if (cyc == 4) begin
      foreach (hits[i]) `checkd(hits[i], 4 * (i % 2));
      foreach (based_hits[i]) `checkd(based_hits[i], 4 * ((i + 1) % 2));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
