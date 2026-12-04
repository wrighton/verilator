// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
  rand int x;
  int arr[3];
endclass

module t;
  function automatic int plus3(int k);
    return k + 3;
  endfunction

  initial begin
    Cls o;
    o = new;
    void'(o.randomize() with {plus3(x) < 10;});
    void'(o.randomize() with {foreach (arr[j]) x != plus3(j);});
  end
endmodule
