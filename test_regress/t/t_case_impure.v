// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int cnt;

  function automatic int count(int v);
    ++cnt;
    return v;
  endfunction

  // Items are evaluated in order, each at most once, until the first match
  function automatic int pick(int x);
    case (x)
      count(1): return 10;
      count(2), count(3): return 20;
      default: return 30;
    endcase
  endfunction

  class Cls;
    int m;
    function new(int m);
      this.m = m;
    endfunction
  endclass

  typedef struct {int m;} s_t;

  // An item expression that writes what the case expression reads does not change the value
  // compared: the case expression is evaluated once, before the items
  int seq;
  bit [6:0] sel7;
  logic [64:0] sel65;
  string sels;
  int idx;
  bit en;
  logic m1;
  wire tri1b = en ? 1'b0 : 1'bz;

  function automatic int setsel(int id, int v);
    seq = seq * 10 + id;
    sel7 = 7'd77;
    idx = 3;
    m1 = 1'b1;
    return v;
  endfunction

  function automatic logic [64:0] set65(int id);
    seq = seq * 10 + id;
    sel65 = '1;
    return '1;
  endfunction

  function automatic string setstr(int id);
    seq = seq * 10 + id;
    sels = "zz";
    return "zz";
  endfunction

  class Sel;
    int m;
    function int bump(int v);
      m = 7;
      return v;
    endfunction
    function int pick();
      case (m)
        bump(7): return 1;
        default: return 2;
      endcase
    endfunction
  endclass

  initial begin
    int hit;
    cnt = 0;
    `checkd(pick(1), 10);
    `checkd(cnt, 1);
    cnt = 0;
    `checkd(pick(2), 20);
    `checkd(cnt, 2);
    cnt = 0;
    `checkd(pick(3), 20);
    `checkd(cnt, 3);
    cnt = 0;
    `checkd(pick(4), 30);
    `checkd(cnt, 3);
    // The case expression is evaluated once
    cnt = 0;
    case (count(
        2
    ))
      count(1): hit = 1;
      count(2): hit = 2;
      default: hit = 3;
    endcase
    `checkd(hit, 2);
    `checkd(cnt, 3);
    // A member select of an impure case expression is also evaluated once
    begin
      Cls cq[$];
      s_t sq[$];
      Cls c;
      c = new(2);
      cq.push_back(c);
      c = new(5);
      cq.push_back(c);
      case (cq.pop_front().m)
        1: hit = 1;
        2: hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(cq.size(), 1);
      sq.push_back('{m: 2});
      sq.push_back('{m: 5});
      case (sq.pop_front().m)
        1: hit = 1;
        2: hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(sq.size(), 1);
    end
    // Case expressions whose operands an item expression writes
    for (int v = 0; v < 3; ++v) begin
      bit b;
      int arr[4];
      Sel s;
      b = 1'b1;
      sel7 = 7'(v);
      seq = 0;
      case ({
        b, sel7
      })
        8'(setsel(1, 205)): hit = 1;
        8'(setsel(2, 128 + v)): hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 12);
      sel7 = 7'(v);
      seq = 0;
      case (sel7)
        7'(setsel(1, 77)): hit = 1;
        7'(setsel(2, 78)), 7'(v): hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 12);
      sel7 = 7'(v);
      seq = 0;
      casez (sel7)
        7'(setsel(1, 77)): hit = 1;
        7'b1??????: hit = 2;
        7'b0??????: hit = 3;
      endcase
      `checkd(hit, 3);
      `checkd(seq, 1);
      sel7 = 7'(v);
      seq = 0;
      case (sel7) inside
        [7'(setsel(1, 70)) : 7'd80]: hit = 1;
        [7'd0 : 7'd2]: hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      sel7 = 7'(v);
      seq = 0;
      case (sel7) inside
        [7'd70 : 7'(setsel(1, 80))]: hit = 1;
        [7'd0 : 7'd2]: hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      sel7 = 7'(v);
      seq = 0;
      priority case (sel7)
        7'(setsel(1, 77)): hit = 1;
        7'(v): hit = 2;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      // An item that writes the case expression's operand directly
      sel7 = 7'(v);
      case (sel7)
        ++sel7: hit = 1;
        7'(v): hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      begin
        int q[$];
        q = '{70, 71};
        sel7 = 7'(v);
        case (sel7) inside
          [7'(q.pop_front()) : 7'd80]: hit = 1;
          [7'd0 : 7'd2]: hit = 2;
          default: hit = 3;
        endcase
        `checkd(hit, 2);
        `checkd(q.size(), 1);
      end
      // A constant case expression with items that have side effects
      sel7 = 7'(v);
      seq = 0;
      case (1'b1)
        setsel(1, 1) == 0: hit = 1;
        sel7 == 7'd77: hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      sel65 = 65'(v);
      seq = 0;
      case (sel65)
        set65(1): hit = 1;
        65'(v): hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      sels = v == 0 ? "a" : "b";
      seq = 0;
      case (sels)
        setstr(1): hit = 1;
        "a", "b": hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      arr = '{10, 11, 12, 13};
      idx = v;
      seq = 0;
      case (arr[idx])
        setsel(1, 13): hit = 1;
        10 + v: hit = 2;
        default: hit = 3;
      endcase
      `checkd(hit, 2);
      `checkd(seq, 1);
      s = new;
      s.m = v;
      `checkd(s.pick(), 2);
    end
    // Also with a net in the case expression
    en = 1'b1;
    m1 = 1'b0;
    #1;
    seq = 0;
    case ({
      tri1b, m1
    })
      {1'b0, 1'(setsel(1, 1))} : hit = 1;
      {1'b0, 1'(setsel(2, 0))} : hit = 2;
      default: hit = 3;
    endcase
    `checkd(hit, 2);
    `checkd(seq, 12);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
