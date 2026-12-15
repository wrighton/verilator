// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;

  event e1;

  initial begin
    e1.bad_method();
  end

  // A method that is not an event method has no value
  initial begin
    int r;
    r = e1.bad_value_method();
  end

endmodule
