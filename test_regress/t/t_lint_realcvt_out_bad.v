// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  // An integral output written to a real is converted to a real; an inout is also read as an
  // integer
  task automatic t_out(output int o);
    o = 1;
  endtask
  task automatic t_inout(inout int o);
    o = o + 1;
  endtask
  initial begin
    real r_out;
    real r_inout;
    t_out(r_out);  // No warning
    t_inout(r_inout);
  end

endmodule
