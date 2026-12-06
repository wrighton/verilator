// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// rand_mode() of an unpacked struct whose members constraints name

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  rand bit [7:0] x;
  rand bit [7:0] y;
} inner_t;

typedef struct {
  rand bit [7:0] x;
  rand inner_t in;
} outer_t;

class WithStruct;
  rand outer_t s;
  rand bit [7:0] z;
  constraint c {
    s.x != 0;
    s.in.y > 8'd10;
    z == s.x;
  }
endclass

// The same through rand handles, the inner one off: the structs of its object are held
// (IEEE 1800-2023 18.8), those of another handle's not
class Holds;
  rand outer_t s;
  rand outer_t sa[2];
endclass

class Mid;
  rand Holds h;
  rand Holds h2;
endclass

class ViaHandle;
  rand Mid m;
  rand bit [7:0] z;
  constraint c {
    z == m.h.s.x;
    m.h.s.in.y > 8'd10;
    m.h.sa[1].in.x != 0;
    m.h2.s.in.y > 8'd10;
  }
endclass

module t;
  initial begin
    automatic WithStruct ws = new;
    automatic ViaHandle vh = new;
    automatic bit changed = 0;
    int ok;
    ws.s.rand_mode(0);
    ws.s.x = 8'd5;
    ws.s.in.y = 8'd20;
    for (int i = 0; i < 20; ++i) begin
      if (ws.randomize() != 1) $stop;
      if (ws.z != 8'd5 || ws.s.x != 8'd5 || ws.s.in.y != 8'd20) $stop;
    end
    ws.s.rand_mode(1);
    for (int i = 0; i < 20; ++i) begin
      if (ws.randomize() != 1) $stop;
      if (ws.s.x == 0 || ws.s.in.y <= 8'd10 || ws.z != ws.s.x) $stop;
      if (ws.s.x != 8'd5) changed = 1;
    end
    if (!changed) $stop;
    vh.m = new;
    vh.m.h = new;
    vh.m.h2 = new;
    vh.m.h.s.x = 8'd5;
    vh.m.h.s.in.y = 8'd20;
    vh.m.h.sa[1].in.x = 8'd7;
    vh.m.h2.s.in.y = 8'd20;
    vh.m.h.rand_mode(0);
    changed = 0;
    for (int i = 0; i < 20; ++i) begin
      ok = vh.randomize();
      `checkd(ok, 1);
      `checkd(vh.z, 8'd5);
      `checkd(vh.m.h.s.x, 8'd5);
      `checkd(vh.m.h.s.in.y, 8'd20);
      `checkd(vh.m.h.sa[1].in.x, 8'd7);
      `checkd(vh.m.h2.s.in.y > 8'd10, 1'b1);
      if (vh.m.h2.s.in.y != 8'd20) changed = 1;
    end
    `checkd(changed, 1'b1);
    // A held member is state, so it cannot take another value
    ok = vh.randomize() with {m.h.s.x == 8'd9;};
    `checkd(ok, 0);
    `checkd(vh.m.h.s.x, 8'd5);
    vh.m.h.rand_mode(1);
    changed = 0;
    for (int i = 0; i < 20; ++i) begin
      ok = vh.randomize();
      `checkd(ok, 1);
      `checkd(vh.m.h.s.in.y > 8'd10, 1'b1);
      `checkd(vh.z, vh.m.h.s.x);
      `checkd(vh.m.h.sa[1].in.x != 0, 1'b1);
      if (vh.m.h.s.x != 8'd5) changed = 1;
    end
    `checkd(changed, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
