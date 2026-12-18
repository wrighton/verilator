// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An NBA to a class property is updated in the NBA region, after the clocked logic the same
// process triggers in that time step accessed the property in the Active region
// (IEEE 1800-2023 4.4.2.2, 4.4.2.3, 10.4.2)

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Prop;
  logic [6:0] p;
  logic [6:0] a[3:1];
  logic [6:0] q;
  logic [6:0] r;
  logic [6:0] s;
  logic [6:0] t;
  logic [6:0] u;
  function void set_q(logic [6:0] v);
    q = v;
  endfunction
  function logic [6:0] get_s();
    return s;
  endfunction
  static function void set_t(Prop h, logic [6:0] v);
    h.t = v;
  endfunction
  static function logic [6:0] get_u(Prop h);
    return h.u;
  endfunction
endclass

module t;
  Prop pr = new;

  // Blocking writes through a handle, also into an element, and in methods
  bit clk_p;
  bit clk_a;
  bit clk_q;
  bit clk_t;
  always @(posedge clk_p) pr.p = 7'h7f;
  always @(posedge clk_a) pr.a[2] = 7'h7f;
  always @(posedge clk_q) pr.set_q(7'h7f);
  always @(posedge clk_t) Prop::set_t(pr, 7'h7f);
  initial begin
    for (int i = 1; i <= 9; ++i) begin
      #1 clk_p = 1;
      pr.p <= 7'(i * 5);
      #1 `checkh(pr.p, 7'(i * 5));
      clk_p = 0;
      #1 clk_a = 1;
      pr.a[2] <= 7'(i * 5 + 1);
      #1 `checkh(pr.a[2], 7'(i * 5 + 1));
      clk_a = 0;
      #1 clk_q = 1;
      pr.q <= 7'(i * 5 + 2);
      #1 `checkh(pr.q, 7'(i * 5 + 2));
      clk_q = 0;
      #1 clk_t = 1;
      pr.t <= 7'(i * 5 + 3);
      #1 `checkh(pr.t, 7'(i * 5 + 3));
      clk_t = 0;
    end
  end

  // Reads through a handle, also in methods, see the value before the update
  bit clk_r;
  bit clk_s;
  bit clk_u;
  logic [6:0] got_r;
  logic [6:0] got_s;
  logic [6:0] got_u;
  always @(posedge clk_r) got_r = pr.r;
  always @(posedge clk_s) got_s = pr.get_s();
  always @(posedge clk_u) got_u = Prop::get_u(pr);
  initial begin
    pr.r = 0;
    pr.s = 1;
    pr.u = 2;
    for (int i = 1; i <= 9; ++i) begin
      #1 clk_r = 1;
      pr.r <= 7'(i * 7);
      #1 `checkh(got_r, 7'((i - 1) * 7));
      clk_r = 0;
      #1 clk_s = 1;
      pr.s <= 7'(i * 7 + 1);
      #1 `checkh(got_s, 7'((i - 1) * 7 + 1));
      clk_s = 0;
      #1 clk_u = 1;
      pr.u <= 7'(i * 7 + 2);
      #1 `checkh(got_u, 7'((i - 1) * 7 + 2));
      clk_u = 0;
    end
  end

  initial begin
    #100;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
