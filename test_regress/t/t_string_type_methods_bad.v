// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2014 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;

  string s;
  integer i;

  // Check constification
  initial begin
    s = "1234";
    i = s.len(0);  // BAD
    s.itoa;  // BAD
    s.itoa(1, 2, 3);  // BAD
    s.bad_no_such_method();  // BAD
  end

  // A method writing its string does not write a parameter
  localparam string P = "abc";
  localparam string PA[2] = '{"abc", "def"};
  initial begin
    P.putc(0, "X");  // BAD
    PA[1].putc(0, "Y");  // BAD
  end

  // A string method used as a value must exist and return a value
  initial begin
    int r;
    int sa[string];
    int w[*];
    s = "ab";
    r = s.bad_value_method();  // BAD
    r = s.putc(0, "x");  // BAD
    r = 1 + s.itoa(5);  // BAD
    sa["ab"] = 1;
    r = sa.sum() with (item.index.bad_member);  // BAD
    r = sa.sum() with (item.index.hextoa(5));  // BAD
    w["ab"] = 1;
    r = w.sum() with (item.index.bad_member);  // BAD
  end

endmodule
