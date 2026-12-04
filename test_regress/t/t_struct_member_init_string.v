// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Unpacked struct string members take their initializers, also as elements of containers and
// as the value read past the end of a queue or at a missing key of an associative array

typedef struct {
  string s = "a\"b\tc";
  string e = "";
  bit [6:0] v = 7'h5a;
} str_t;

class Holder;
  str_t m;
  str_t items[2];
endclass

module t;
  str_t one;
  str_t arr[3];
  str_t q[$];
  str_t aa[int];

  initial begin
    automatic Holder h = new;
    automatic str_t loc;
    `checks(one.s, "a\"b\tc");
    `checks(one.e, "");
    `checks(arr[2].s, "a\"b\tc");
    `checks(loc.s, "a\"b\tc");
    `checks(h.m.s, "a\"b\tc");
    `checks(h.items[1].s, "a\"b\tc");
    // Read past the end or at a missing key
    `checks(q[4].s, "a\"b\tc");
    `checks(aa[4].s, "a\"b\tc");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
