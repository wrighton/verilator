// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dist of a real of a type declared is of a real, as one of a real is: its ranges of real
// values, with ':/' (IEEE 1800-2023 18.5.3), compare as real; in a property a dist is as an
// inside of its items (16.14.2)
typedef real r_t;

module t;
  logic clk;
  r_t x;
  real y;
  int npass;
  int nfail;
  int nreal;
  int ntol;
  int ntolfail;

  always #5 clk = ~clk;

  a_typedef :
  assert property (@(posedge clk) x dist {[1.4 : 1.9] :/ 1, 3.0 := 1}) npass++;
  else nfail++;
  a_real :
  assert property (@(posedge clk) y dist {[1.4 : 1.9] :/ 1}) nreal++;
  // And a tolerance range of a real center
  a_tolerance :
  assert property (@(posedge clk) x dist {[1.0 +/- 0.25] :/ 1}) ntol++;
  else ntolfail++;

  initial begin
    clk = 0;
    x = 1.2;
    y = 1.5;
    npass = 0;
    nfail = 0;
    nreal = 0;
    ntol = 0;
    ntolfail = 0;
    #12;
    x = 1.5;
    #10;
    x = 3.0;
    #10;
    `checkd(nfail, 1);
    `checkd(npass, 2);
    `checkd(nreal, 3);
    `checkd(ntol, 1);
    `checkd(ntolfail, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
