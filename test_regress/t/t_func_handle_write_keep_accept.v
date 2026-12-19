// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Constant expressions calling functions that may write through a class handle or a
// hierarchical reference are evaluated as before

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Ctr;
  int n;
  static function int fs(int v);
    Ctr c;
    if (v < 0) c.n++;
    return v;
  endfunction
endclass

module sub;
  int cnt;
endmodule

module t;
  sub u ();

  function automatic int fd(int v);
    Ctr c;
    if (v < 0) c.n++;
    return v;
  endfunction

  function automatic logic [15:0] fc16(Ctr c, logic [15:0] v);
    c.n++;
    return v;
  endfunction

  function automatic int fdx(int v);
    if (v > 100) u.cnt++;
    return v;
  endfunction

  typedef enum int {
    A = (((fdx(2) inside {2, 3})) ? 2 : 1),
    B,
    C
  } en_t;
  typedef struct {int a = fd(2) * 0 + 2;} sdef_t;
  typedef enum logic [69:0] {
    W1 = 70'h1,
    W2 = 70'h2,
    W4 = 70'h4
  } wen_t;

  localparam int P = ((fd(2) inside {2, 3})) ? 2 : 1;

  bit armed;

  // Writes through a handle once armed, and never satisfies the event control
  function automatic bit gate(Ctr c);
    if (armed && c.n == 0) c.n++;
    return 0;
  endfunction

  bit clk;
  int cyc;
  Ctr g;
  event ev;
  bit awakened;
  bit a1 = 1;
  logic [3:0] a4 = 4'b1010;
  logic [15:0] a16 = 16'hABCD;
  logic [7:0] r8;
  bit [15:0] r16;
  int ud[(fd(2) * 0 + 2)];
  int pa[4];
  int qm[$:(fd(2) * 0 + 2)];
  int qe[$:((fd(2) == fd(2)) ? 2 : 1)];
  int sa[6] = '{0, 1, 2, 3, 4, 5};
  int sr[2];
  wen_t wv;
  sdef_t sd;
  typedef struct {
    logic [7:0] a;
    logic [7:0] b;
  } us_t;
  us_t us;
  Ctr hs;
  int hits;

  initial repeat (24) #5 clk = !clk;
  always @(posedge clk) cyc <= cyc + 1;
  always @(posedge clk iff ((fd(cyc) * 0) == 0)) hits <= hits + 1;

  assert property (@(posedge clk) ##2 ($past(cyc, ((fd(2) == fd(2)) ? 2 : 1)) == cyc - 2));
  assert property (@(posedge clk) a1 ##(((fd(2) inside {2, 3})) ? 2 : 1) a1);
  assert property (@(posedge clk) a1 [* (fd(2) * 0 + 2)]);
  assert property (@(posedge clk) always [0:(((Ctr::fs(2) inside {2, 3})) ? 2 : 1)] a1);

  initial begin
    #1;
    r8 = {(((fd(2) inside {2, 3})) ? 2 : 1) {a4}};
    `checkd(r8, 8'hAA);
    `checkd(32'(a16[0+:(((Ctr::fs(2) inside {2, 3})) ? 2 : 1)*2]), 32'hD);
    pa = '{(((fdx(2) inside {2, 3})) ? 2 : 1) {7}, 0, 0};
    `checkd(pa[1], 7);
    r16 = {>>(fd(2) * 0 + 2){8'h12, 8'h34}};
    `checkd(r16, 16'h1234);
    `checkd(32'(B), 3);
    `checkd($size(ud), 2);
    qm = '{1, 2};
    `checkd(qm.size(), 2);
    qe = '{1, 2};
    `checkd(qe.size(), 2);
    sr = sa[(fd(2) * 0 + 2)-2+:2];
    `checkd(sr[0], 0);
    `checkd(sr[1], 1);
    wv = W1;
    wv = wv.next(((Ctr::fs(2) inside {2, 3})) ? 2 : 1);
    wv = wv.prev(((Ctr::fs(2) inside {2, 3})) ? 2 : 1);
    `checkd(wv, W1);
    `checkd(P, 2);
    `checkd(sd.a, 2);
    hs = new;
    us = {>>{fc16(hs, 16'h1234)}};
    `checkd(us.a, 8'h12);
    `checkd(us.b, 8'h34);
    g = new;
    fork
      begin
        // The condition is evaluated through a copy, so warned about as a possible side effect
        // verilator lint_off SIDEEFFECT
        @(ev iff gate(g));
        // verilator lint_on SIDEEFFECT
        awakened = 1;
      end
    join_none
    #5;
    `checkd(g.n, 0);
    armed = 1;
    ->ev;
    #1;
    `checkd(g.n, 1);
    `checkd(awakened, 0);
    #200;
    `checkd(hits, 12);
    #200;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
