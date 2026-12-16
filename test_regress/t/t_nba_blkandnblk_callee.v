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

// Variables written by blocking assignments in functions called by clocked logic, and by
// nonblocking assignments in another process in the same time step (IEEE 1800-2023 4.9.3,
// 4.9.4, 10.4.1, 10.4.2):
// - callee_class: class functions, which are not inlined, also called by combinational logic
//   with BLKANDNBLK waived: no ordering edge, values as before
// - callee_inline: a function inlined into the procedure: ordered before the commit, as a
//   direct write is, so the nonblocking value is left and the procedure reads its own write
// - callee_dpi: a function reached only from C through a context DPI import, never inlined:
//   no ordering edge, values as IEEE gives
// - callee_flagged: a procedure calling a function that is not inlined is ordered when another
//   procedure's direct clocked write orders the variable
class D;
  static int y;
  static function void f();
    y = 2;
  endfunction
endclass

module t;
  callee_class u_class ();
  callee_inline u_inline ();
  callee_dpi u_dpi ();
  callee_flagged u_flagged ();

  initial begin
    wait (u_class.done && u_inline.done && u_dpi.done && u_flagged.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

class C;
  static logic [7:0] y;
  static logic [7:0] n[2];
  static function void f(logic [7:0] v);
    y = v;
  endfunction
  static function void g(int i);
    n[i] = 2;
  endfunction
endclass

module callee_class;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] x = 0;
  logic [7:0] m[2];
  int i = 1;

  // Also calling a function combinational logic calls, with BLKANDNBLK waived
  always @(a) begin
    x = 8'h22;
    C::f(a);
  end
  always_comb C::f(c);

  // Clocked
  always @(posedge clk) begin
    m[i] = 2;
    C::g(i);
  end

  initial begin
    #STEP;
    a = 8'hff;
    clk = 1;
    x <= 8'h11;
    C::y <= 8'h44;
    m[1] <= 1;
    C::n[1] <= 1;
    #STEP;
    `checkh(x, 8'h11);
    `checkh(C::y, 8'h44);
    `checkh(m[1], 8'h01);
    `checkh(C::n[1], 8'h01);
    done = 1;
  end
endmodule

module callee_inline;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 8'h22;
  logic [7:0] d = 8'h55;
  logic [7:0] x = 0;
  logic [7:0] r = 0;

  function automatic void fw(logic [7:0] v);
    x = v;
  endfunction

  always @(posedge clk) begin
    fw(a);
    r = x;
  end

  initial begin
    #STEP;
    clk = 1;
    x <= d;  // Nonblocking update from another process in the same time step
    #STEP;
    `checkh(x, 8'h55);
    `checkh(r, 8'h22);
    done = 1;
  end
endmodule

module callee_dpi_m #(
    parameter int P = 0
) (
    input logic clk,
    input logic a,
    input logic d,
    output logic [1:0] xo,
    output logic [1:0] r
);
  logic [1:0] x = 2'b00;
  export "DPI-C" function fw;
  import "DPI-C" context function void call_fw(input bit v);
  function void fw(input bit v);
    x[0] = v;
  endfunction
  if (P == 0) begin : g_func
    always @(posedge clk) begin
      call_fw(a);
      r = x;
    end
  end
  else begin : g_direct
    always @(posedge clk) begin
      x[0] = a;
      r = x;
    end
  end
  always @(posedge clk) x[0] <= d;
  always @(posedge clk) x[1] <= a ^ d;
  assign xo = x;
endmodule
module callee_dpi;
  bit done = 0;  // Set when this case has passed
  logic clk = 1'b0;
  logic a = 1'b0;
  logic d = 1'b0;
  logic [1:0] x0, x1, r0, r1;
  callee_dpi_m #(
      .P(0)
  ) m0 (
      .clk(clk),
      .a(a),
      .d(d),
      .xo(x0),
      .r(r0)
  );
  task automatic step(logic na, logic nd, logic [1:0] exp_r, logic [1:0] exp_x);
    a = na;
    d = nd;
    #1;
    clk = 1'b1;
    #1;
    `checkh(r0, exp_r);
    `checkh(x0, exp_x);
    clk = 1'b0;
    #1;
  endtask
  initial begin
    // r = {old x[1], a}; then the NBAs give x = {a ^ d, d}
    step(1'b1, 1'b0, 2'b01, 2'b10);
    step(1'b0, 1'b1, 2'b10, 2'b11);
    step(1'b1, 1'b1, 2'b11, 2'b01);
    step(1'b0, 1'b0, 2'b00, 2'b00);
    done = 1;
  end
endmodule

module callee_flagged;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  int x = 0;
  int r = 0;

  logic clk2 = 0;

  // Calls a function writing an NBA target, so gets no ordering edge of its own, but is ordered
  // as the other procedure's direct write orders 'x'. That one runs on another clock, so no
  // process may write 'x' between the reads and writes of this one.
  always @(posedge clk) begin
    x = 2;
    D::f();
    r = x;
  end
  always @(posedge clk2) x = 3;
  always @(posedge clk) begin
    x <= 5;
    D::y <= 7;
  end

  initial begin
    #STEP;
    clk = 1;
    #STEP;
    `checkh(x, 5);
    `checkh(D::y, 7);
    `checkh(r, 2);
    clk2 = 1;
    #STEP;
    `checkh(x, 3);
    done = 1;
  end
endmodule
