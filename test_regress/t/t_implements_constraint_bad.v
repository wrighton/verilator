// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An interface class cannot contain constraints (IEEE 1800-2023 8.26); a class implementing it can

interface class Icls;
  constraint c_bad {1 == 1;}
  pure virtual function int get();
endclass

class Cls implements Icls;
  rand bit [3:0] v;
  constraint c_ok {v > 2;}
  virtual function int get();
    return int'(v);
  endfunction
endclass

module t;
  initial begin
    automatic Cls c = new;
    void'(c.randomize());
  end
endmodule
