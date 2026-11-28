// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A 'case inside' item that is an unpacked array matches any of its elements, as with
// 'inside' (IEEE 1800-2023 12.5.4, 11.4.13)
class Cls;
  bit [3:0] f;
endclass

module sub;
  bit [3:0] v;
endmodule

module t;
  localparam int ODD_P[3] = '{1, 3, 5};
  localparam logic [3:0] WILD_P[2] = '{4'b10x1, 4'b0110};

  int arr[2];
  int r;
  int hits;

  function automatic int pick(int v);
    case (v) inside
      ODD_P: return 1;
      8, [10 : 12]: return 2;
      default: return 0;
    endcase
  endfunction

  int calls;
  function automatic int next();
    ++calls;
    return calls * 2 - 1;
  endfunction

  bit [3:0] sel;
  int misses;
  localparam bit [3:0] SEL_P[2] = '{4'h3, 4'he};
  function automatic bit [3:0] miss();
    ++misses;
    sel = 4'h9;
    return 4'h5;
  endfunction

  sub b ();
  Cls o;
  function automatic bit [3:0] missh();
    b.v = 4'h9;
    return 4'h5;
  endfunction
  function automatic bit [3:0] missc();
    o.f = 4'h9;
    return 4'h5;
  endfunction

  int sevens;
  localparam bit [5:0] EIGHT_P[1] = '{6'd8};
  function automatic bit [2:0] seven();
    ++sevens;
    return 3'd7;
  endfunction

  function automatic int pickmix(int v);
    case (v) inside
      0, ODD_P, [20 : 21]: return 1;
      default: return 0;
    endcase
  endfunction

  initial begin
    // Alone, hit and miss
    for (int v = 0; v < 7; ++v) begin
      case (v) inside
        ODD_P: hits += 1;
        default: ;
      endcase
    end
    `checkh(hits, 3);
    // Mixed with values and ranges in other items and in the same item
    `checkh(pick(3), 1);
    `checkh(pick(4), 0);
    `checkh(pick(8), 2);
    `checkh(pick(11), 2);
    `checkh(pickmix(0), 1);
    `checkh(pickmix(5), 1);
    `checkh(pickmix(20), 1);
    `checkh(pickmix(2), 0);
    // X and Z bits of a constant element match any bit
    case (4'b1001) inside
      WILD_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    case (4'b1100) inside
      WILD_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 0);
    // A variable array
    arr[0] = 7;
    arr[1] = 9;
    case (9) inside
      arr: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    // An impure case expression is evaluated once
    r = 0;
    for (int i = 0; i < 4; ++i) begin
      case (next()) inside
        ODD_P: r += 1;
        [7 : 7]: r += 10;
        default: ;
      endcase
    end
    `checkh(calls, 4);
    `checkh(r, 13);
    // An impure term is evaluated once, and the operators of the case expression are sized
    // by each comparison (IEEE 1800-2023 11.6.1), so 3'd7 + 3'd1 against a 6-bit element is 8
    // verilator lint_off WIDTH
    case (seven() + 3'd1) inside
      EIGHT_P: r = 1;
      3'd0: r = 2;
      default: r = 0;
    endcase
    // verilator lint_on WIDTH
    `checkh(r, 1);
    `checkh(sevens, 1);
    // The case expression is evaluated before an item that changes it
    sel = 4'h3;
    case (sel) inside
      miss(): r = 2;
      SEL_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    `checkh(misses, 1);
    `checkh(sel, 4'h9);
    // Also through an operator
    sel = 4'hc;
    case (~sel) inside
      miss(): r = 2;
      SEL_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    `checkh(misses, 2);
    // Also when it reads a hierarchical reference or a class member
    b.v = 4'h3;
    case (b.v) inside
      missh(): r = 2;
      SEL_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    `checkh(b.v, 4'h9);
    o = new;
    o.f = 4'h3;
    case (o.f) inside
      missc(): r = 2;
      SEL_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    `checkh(o.f, 4'h9);
    // An arm of a conditional case expression is read only when selected
    o = null;
    case (o == null ? 4'd3 : o.f) inside
      missh(): r = 2;
      SEL_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    case ((o != null && o.f[0]) ? 4'd14 : 4'd3) inside
      missh(): r = 2;
      SEL_P: r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    // The first matching item is taken
    unique case (5) inside
      ODD_P: r = 1;
      [6 : 7]: r = 2;
    endcase
    `checkh(r, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
