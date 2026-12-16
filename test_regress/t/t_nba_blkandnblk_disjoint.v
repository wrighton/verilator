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

// A variable written by a blocking assignment in an always procedure, and by a nonblocking
// assignment in another, to disjoint parts: the procedure is still made combinational, also
// for parts of elements, and members
typedef struct packed {
  logic f;
  logic g;
} ps_t;
typedef struct {
  logic f;
  logic g;
} us_t;

module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic [1:0] bits;  // Blocking write of one bit, nonblocking of the other
  logic [1:0] hi_bits;  // As 'bits', the blocking write of the higher bit
  logic elems[2];  // Blocking write of one element, nonblocking of the other
  logic [1:0] star_bits;  // As 'bits', under an implicit event control
  logic [1:0] clk_bits;  // Blocking write of one bit in clocked logic, nonblocking of the other
  logic [7:0] el_bits[4];  // Blocking write of one bit of an element, nonblocking of another
  logic inner[2][2];  // Blocking write of one inner element, nonblocking of another
  ps_t el_fields[2];  // Blocking write of one field of an element, nonblocking of the other
  us_t members;  // Blocking write of one member, nonblocking of the other
  int checks = 0;

  always @(a) bits[0] = a;
  always @(posedge clk) bits[1] <= d;
  always @(a) hi_bits[1] = a;
  always @(posedge clk) hi_bits[0] <= d;
  always @(a) elems[0] = a;
  always @(posedge clk) elems[1] <= d;
  always @* star_bits[0] = a;
  always @(posedge clk) star_bits[1] <= d;
  always @(posedge clk) clk_bits[0] = a;
  always @(a) el_bits[0][0] = a;
  always @(posedge clk) el_bits[0][1] <= d;
  always @(a) inner[0][0] = a;
  always @(posedge clk) inner[0][1] <= d;
  always @(a) el_fields[0].f = a;
  always @(posedge clk) el_fields[0].g <= d;
  always @(a) members.f = a;
  always @(posedge clk) members.g <= d;

  task automatic check(logic [1:0] b, logic [1:0] c, string what);
    `checkh(bits, b);
    `checkh(hi_bits, {b[0], b[1]});
    `checkh(elems[0], b[0]);
    `checkh(elems[1], b[1]);
    `checkh(star_bits, b);
    `checkh(clk_bits, c);
    `checkh(el_bits[0][1:0], b);
    `checkh({inner[0][1], inner[0][0]}, b);
    `checkh({el_fields[0].g, el_fields[0].f}, b);
    `checkh({members.g, members.f}, b);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;
    d = 0;
    clk = 1;
    clk_bits[1] <= d;
    #STEP;
    check(2'b01, 2'b01, "both");
    clk = 0;
    d = 1;
    a = 0;
    #STEP;
    check(2'b00, 2'b01, "blocking");
    clk = 1;
    clk_bits[1] <= d;
    #STEP;
    check(2'b10, 2'b10, "nonblocking");
    clk = 0;
    #STEP;
    d = 0;
    a = 1;
    clk = 1;
    clk_bits[1] <= d;
    #STEP;
    check(2'b01, 2'b01, "both in one time step");
    `checkd(checks, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
