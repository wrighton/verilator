// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef enum [3:0] {
                      E01 = 1
                      } my_t;

  my_t e;

  initial begin
    e.bad_no_such_method();
    $stop;
  end

  // A method that is not an enum method has no value
  initial begin
    int r;
    int ea[my_t];
    r = e.bad_value_method();
    ea[E01] = 1;
    r = ea.sum() with (item.index.bad_member);
  end

endmodule
