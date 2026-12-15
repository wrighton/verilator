// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Drivers of a wired net through a non-constant select, whose select or value has an effect,
// each evaluate them
module t;
  logic a = 1'b1;
  logic b = 1'b0;
  int idx = 1;
  function automatic int pick(int i);
    $display("pick %0d", i);
    return i;
  endfunction
  wor [3:0] w;
  assign w[pick(idx)] = a;
  assign w[pick(idx)] = b;
  function automatic logic trace(int n, logic v);
    $display("trace %0d", n);
    return v;
  endfunction
  wor [3:0] v;
  assign v[idx] = trace(1, a);
  assign v[idx] = trace(2, b);
  // Values with an effect other than a function call's
  wor [3:0] u;
  assign u[idx] = $c1("(VL_PRINTF(\"c 1\\n\"), 1)");
  assign u[idx] = $c1("(VL_PRINTF(\"c 2\\n\"), 0)");
  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
