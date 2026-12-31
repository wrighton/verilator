// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Clocked logic reads a variable through C code calling an exported function. It reads the value
// from before the nonblocking assignments of the time step (IEEE 1800-2023 4.4.2), also where
// processes read what each other updates.

module t;
  import "DPI-C" context function int c_read();
  export "DPI-C" function e_read;

  bit clk = 0;
  int n = 0;
  always #5 clk = ~clk;
  always @(posedge clk) n <= n + 1;

  int a = 1;
  int b = 2;
  function int e_read();
    return b;
  endfunction
  always @(posedge clk) a <= c_read() * 3 + 1;
  always @(posedge clk) b <= a * 5 + 2;

  int expect_a = 1;
  int expect_b = 2;
  always @(negedge clk) begin
    if (n > 0) begin
      automatic int new_a = expect_b * 3 + 1;
      expect_b = expect_a * 5 + 2;
      expect_a = new_a;
      `checkh(a, expect_a);
      `checkh(b, expect_b);
    end
    if (n == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
