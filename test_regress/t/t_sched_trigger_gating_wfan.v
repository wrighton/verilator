// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Waits, each in its own process, on methods of many classes overriding one method of their base
// class, called through a handle of the base class

class Base;
  virtual function bit ready(int v);
    return v[0];
  endfunction
endclass

class Spec #(
    int I = 0
) extends Base;
  virtual function bit ready(int v);
    return v >= I % 3 + 1;
  endfunction
endclass

module t #(
    parameter int Size = 4
);
  int cyc = 0;
  int waited[Size];
  for (genvar i = 0; i < Size; ++i) begin : gen_wait
    initial begin
      automatic Spec #(i) spec = new;
      automatic Base waiter = spec;
      // verilator lint_off SIDEEFFECT
      wait (waiter.ready(cyc));
      // verilator lint_on SIDEEFFECT
      waited[i] = cyc;
    end
  end

  initial begin
    repeat (4) #1 cyc += 1;
    foreach (waited[i]) `checkd(waited[i], i % 3 + 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
