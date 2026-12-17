// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define STRINGIFY(x) `"x`"
// verilog_format: on

class Cls;
  int v;
endclass

module t;
  bit clk;
  int which;
  int fd;
  int x;
  int y;
  Cls c0;
  Cls c1;

  initial begin
    if (!$value$plusargs("W=%d", which)) which = 0;
    // A file written before the error keeps its contents
    fd = $fopen($sformatf("%s/out_%0d.log", `STRINGIFY(`TEST_OBJ_DIR), which), "w");
    $fwrite(fd, "Written before\n");
    // Each process accesses a null handle in its own run, and both in the last
    if (which != 0 && which != 2) c0 = new;
    if (which != 1 && which != 2) c1 = new;
    #1 clk = 1;
    #1 $write("Not stopped %0d %0d\n", x, y);
    $finish;
  end

  function automatic int get(Cls c, int process);
    if (which == process || which == 2) $write("Accessing\n");
    return c.v;
  endfunction

  always @(posedge clk) x = get(c0, 0);

  always @(posedge clk) y = get(c1, 1);

endmodule
