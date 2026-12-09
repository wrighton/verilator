// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A nonexistent element of an associative array with 4-state elements reads X, the default of
// its type, unless another default is given (IEEE 1800-2023 7.8.6): all ones with --x-assign 1,
// else 0. A 2-state element reads 0.
class C;
  logic [7:0] m[int];
  logic [7:0] mm[int][int];
endclass

module t;
  typedef logic [7:0] byte4_t;
  typedef logic [14:0] l15_t;
  typedef struct packed {
    logic [3:0] hi;
    logic [3:0] lo;
  } ps_t;
  typedef enum logic [1:0] {
    E0,
    E1
  } e4_t;
`ifdef X_ONE
  localparam logic XB = 1'b1;
`else
  localparam logic XB = 1'b0;
`endif
  logic [7:0] la[int];
  bit [7:0] ba[int];
  logic [69:0] lw[string];
  logic [39:0] lq[*];
  logic [7:0] ld[int] = '{default: 8'h5a};
  logic [7:0] le[int];
  logic [7:0] ln[int][string];
  byte4_t ta[int];
  ps_t pa[int];
  e4_t ea[int];
  l15_t a15[int];
  l15_t w15[*];
  C c;

  function automatic logic [7:0] f(int k);
    logic [7:0] fa[int];
    return fa[k];
  endfunction

  // Members whose initializer gives an associative array keep the type default
  typedef logic [7:0] lassoc_t[int];
  typedef struct {lassoc_t values;} inner_t;
  typedef struct {
    inner_t payload = '{values: '{3: 8'h44}};
    lassoc_t given = '{3: 8'h55, default: 8'h66};
  } outer_t;
  outer_t so;

  initial begin
    la[1] = 8'h11;
    ba[1] = 8'h22;
    le = '{default: 8'h33};
    c = new;
    `checkh(la[7], {8{XB}});
    `checkh(la[1], 8'h11);
    `checkh(ba[7], 8'h00);
    `checkh(lw["zz"], {70{XB}});
    `checkh(lq[9], {40{XB}});
    `checkh(ld[3], 8'h5a);
    `checkh(le[3], 8'h33);
    `checkh(ln[1]["x"], {8{XB}});
    `checkh(c.m[4], {8{XB}});
    `checkh(c.mm[1][2], {8{XB}});
    `checkh(f(3), {8{XB}});
    `checkh(ta[2], {8{XB}});
    `checkh(pa[2], {8{XB}});
    `checkh(ea[2], {2{XB}});
    `checkh(a15[2], {15{XB}});
    `checkh(w15[2], {15{XB}});
    `checkh(so.payload.values[3], 8'h44);
    `checkh(so.payload.values[9], {8{XB}});
    `checkh(so.given[9], 8'h66);
    so.given = '{4: 8'h77};
    `checkh(so.given[9], {8{XB}});
    la.delete();
    `checkh(la[1], {8{XB}});
    `checkh(la.num(), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
