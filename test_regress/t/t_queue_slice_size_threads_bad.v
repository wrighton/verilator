// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define STRINGIFY(x) `"x`"
// verilog_format: on

module t;
  bit clk;
  int which;
  int fd;
  int src[$];
  int q[$];
  int d[];

  initial begin
    if (!$value$plusargs("W=%d", which)) which = 0;
    // The failing process writes its target to this file, which shows it unchanged
    fd = $fopen($sformatf("%s/values_%0d.log", `STRINGIFY(`TEST_OBJ_DIR), which), "w");
    src = {5, 6, 7};
    q = {1, 2, 3, 4};
    d = {1, 2, 3, 4};
    #1 clk = 1;
    #1 $write("Not stopped %p %p\n", q, d);
    $finish;
  end

  // Each process assigns a slice of the wrong size in its own run
  always @(posedge clk)
    if (which == 0) begin
      q[1:2] = src;  // IEEE 1800-2023 7.6
      $fwrite(fd, "q %p\n", q);
    end

  always @(posedge clk)
    if (which == 1) begin
      d[1:2] = src;  // IEEE 1800-2023 7.6
      $fwrite(fd, "d %p\n", d);
    end

endmodule
