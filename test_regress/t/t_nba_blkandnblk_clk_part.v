// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// Parts of variables written by blocking assignments in clocked logic, and by nonblocking
// assignments: the nonblocking update of an overlapping part from another process in the same
// time step comes last, in the NBA region (IEEE 1800-2023 4.9.3, 4.9.4), while a part only the
// procedure's own nonblocking assignment overlaps needs no ordering, nor does a variable
// written by a blocking and a nonblocking assignment in the same procedure only.
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [3:0] a = 0;
  logic [7:0] p = 0;  // Bits 3:0 written by the blocking assignment, bit 2 by an initial process
  logic [3:0] s = 0;  // Bit 2 written by the blocking assignment, all by the same procedure
  // Bit 5 written by the blocking assignment, all by the same procedure, bit 5 by an initial
  // process
  logic [7:0] u = 0;
  logic w;  // Written by a blocking and a nonblocking assignment in the same procedure only
  int checks = 0;

  always @(posedge clk) p[3:0] = a;
  always @(posedge clk) begin
    s[2] = a[0];
    s <= {4{a[1]}};
  end
  always @(posedge clk) begin
    u[5] = a[0];
    u <= {8{a[1]}};
  end
  always @(posedge clk) begin
    w = a[2];
    w <= a[3];
  end

  task automatic check(logic [7:0] expP, logic [3:0] expS, logic [7:0] expU, string what);
    `checkh(p, expP);
    `checkh(s, expS);
    `checkh(u, expU);
    `checkh(w, a[3]);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 4'b0011;
    clk = 1;  // Blocking writes
    #STEP;
    check(8'b0000_0011, 4'b1111, 8'b1111_1111, "blocking");
    clk = 0;
    s[1] <= 1'b0;  // Nonblocking update of a part the blocking assignment does not write
    u[5] <= 1'b0;  // Nonblocking update of the part the blocking assignment writes
    #STEP;
    check(8'b0000_0011, 4'b1101, 8'b1101_1111, "nonblocking of another part");
    a = 4'b0000;
    clk = 1;  // Blocking write in the active region
    p[2] <= 1'b1;  // Nonblocking update of an overlapping part later in the same time step
    #STEP;
    check(8'b0000_0100, 4'b0000, 8'b0000_0000, "nonblocking after blocking in one time step");
    `checkd(checks, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
