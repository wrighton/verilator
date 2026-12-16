// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Variables written by blocking assignments in clocked logic and by nonblocking assignments from
// other processes, and parts of variables such writes do not overlap: each case checks the values
// IEEE 1800-2023 4.9.3 and 4.9.4 give, also with more than one thread. The cases are in modules
// of their own.

// ---- clk_order
// Variables a bit of which is written by a blocking assignment in clocked logic, and which nonblocking
// assignments from another process update in the same time step: whole, and bits below and
// above it, in every order. The nonblocking updates come last, in the NBA region (IEEE
// 1800-2023 4.9.3, 4.9.4), whatever the order of the nonblocking assignments. Also when the
// procedure reads a continuous function of the variable (clk_cycle_clk_order).
module clk_order;
  bit done = 0;  // Set when this case has passed
  clk_bits_clk_order u_bits ();
  clk_cycle_clk_order u_cycle ();

  initial begin
    wait (u_bits.done && u_cycle.done);
    done = 1;
  end
endmodule

module clk_bits_clk_order;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic [7:0] q0 = 0;
  logic [7:0] q1 = 0;
  logic [7:0] q2 = 0;
  logic [7:0] q3 = 0;
  logic [7:0] q4 = 0;
  logic [7:0] q5 = 0;
  logic [7:0] q6 = 0;
  logic [7:0] q7 = 0;

  always @(posedge clk) q0[5] = a;
  always @(posedge clk) q1[5] = a;
  always @(posedge clk) q2[5] = a;
  always @(posedge clk) q3[5] = a;
  always @(posedge clk) q4[5] = a;
  always @(posedge clk) q5[5] = a;
  always @(posedge clk) q6[5] = a;
  always @(posedge clk) q7[5] = a;

  initial begin
    #STEP;
    a = 1;
    clk = 1;  // Blocking writes in the active region
    // Nonblocking updates later in the same time step
    q0 <= 8'h00;
    q0[2] <= 1'b1;
    q1[2] <= 1'b1;
    q1 <= 8'h00;
    q2[2] <= 1'b1;
    q2[6] <= 1'b1;
    q2 <= 8'h00;
    q3[2] <= 1'b1;
    q3 <= 8'h00;
    q3[6] <= 1'b1;
    q4[6] <= 1'b1;
    q4[2] <= 1'b1;
    q4 <= 8'h00;
    q5[6] <= 1'b1;
    q5 <= 8'h00;
    q5[2] <= 1'b1;
    q6 <= 8'h00;
    q6[2] <= 1'b1;
    q6[6] <= 1'b1;
    q7 <= 8'h00;
    q7[6] <= 1'b1;
    q7[2] <= 1'b1;
    #STEP;
    `checkh(q0, 8'b00000100);
    `checkh(q1, 8'b00000000);
    `checkh(q2, 8'b00000000);
    `checkh(q3, 8'b01000000);
    `checkh(q4, 8'b00000000);
    `checkh(q5, 8'b00000100);
    `checkh(q6, 8'b01000100);
    `checkh(q7, 8'b01000100);
    done = 1;
  end
endmodule

module clk_cycle_clk_order;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] d = 8'h22;
  logic [7:0] v = 0;
  wire [7:0] w = v + 8'd1;
  logic [7:0] z;

  always @(posedge clk) begin
    z = w;
    v = w;
  end
  always @(posedge clk) v <= d;

  initial begin
    #STEP;
    d = 8'h36;
    clk = 1;  // Blocking z = 1, v = 1, then the nonblocking v = 36
    #STEP;
    `checkh(v, 8'h36);
    `checkh(w, 8'h37);
    `checkh(z, 8'h01);
    clk = 0;
    #STEP;
    d = 8'h40;
    clk = 1;
    #STEP;
    `checkh(v, 8'h40);
    `checkh(w, 8'h41);
    `checkh(z, 8'h37);
    done = 1;
  end
endmodule

// ---- disjoint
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

module disjoint;
  bit done = 0;  // Set when this case has passed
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
    done = 1;
  end
endmodule

// ---- comb_cowriter
// A variable written by combinational logic in a part no nonblocking assignment updates, by a
// blocking assignment in clocked logic overlapping what a nonblocking assignment updates, and by
// that nonblocking assignment: ordering the clocked write before the commit does not run the
// combinational logic again (IEEE 1800-2023 4.9.3, 4.9.4)
module comb_cowriter;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic clk2 = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  logic [3:0] a = 0;

  always @(a) x[3:0] = a;
  always @(posedge clk2) x[5:0] = c[5:0];
  always @(posedge clk) x[7:4] <= d[7:4];

  initial begin
    #STEP;
    a = 4'h1;
    #STEP;
    `checkh(x[3:0], 4'h1);
    c = 8'h2a;
    clk2 = 1;
    #STEP;
    `checkh(x[5:0], 6'h2a);
    done = 1;
  end
endmodule

module t;
  clk_order u_clk_order ();
  disjoint u_disjoint ();
  comb_cowriter u_comb_cowriter ();

  initial begin
    wait (u_clk_order.done && u_disjoint.done && u_comb_cowriter.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
