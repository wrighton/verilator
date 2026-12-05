// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Under --protect-ids, the strings of the design a constraint reads keep their text, though it
// is a name of the design, and a wide constant of a constraint keeps its value

class SecretText;
  rand int secret_len;
  rand bit [69:0] secret_wide;
  string secret_a;
  string secret_b;
  constraint c {
    secret_len == secret_a.len() + secret_b.len();
    secret_wide == 70'h20_0000_0000_0000_0005;
  }
  function void set();
    $sformat(secret_a, "%s", "secret_len");
    secret_b = "secret_wide";
  endfunction
endclass

module t;
  initial begin
    automatic SecretText o = new;
    int randomize_result;
    o.set();
    randomize_result = o.randomize();
    `checkd(randomize_result, 1)
    `checks(o.secret_a, "secret_len")
    `checks(o.secret_b, "secret_wide")
    `checkd(o.secret_len, 21)
    `checkd(o.secret_wide, 70'h20_0000_0000_0000_0005)
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
