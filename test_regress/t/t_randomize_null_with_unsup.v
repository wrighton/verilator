// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Sized;
  rand int q[];
  constraint c_size {q.size() == 2;}
endclass

module t;
  initial begin
    automatic Sized s = new;
    void'(s.randomize(null) with {q.size() > 0;});
  end
endmodule
