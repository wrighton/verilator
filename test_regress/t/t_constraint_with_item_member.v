// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints reading members of objects through the item of an array
// method's 'with', which the method reads for each element (IEEE 1800-2023
// 7.12.3, 18.5.8.2)

// An index read through an array-method item: the member's base is the
// method's item, not the with-object.
class ItemElem;
  bit [3:0] memb;
endclass
class ItemMemberSumIndex;
  ItemElem q[$];
  bit [7:0] pool[16];
  constraint c { q.sum() with (pool[item.memb]) == 8'h00; }
  function new();
    automatic ItemElem e = new;
    e.memb = 0;
    q.push_back(e);
    pool = '{8'h00, 8'h01, 8'h02, 8'h03, 8'h04, 8'h05, 8'h06, 8'h07,
             8'h08, 8'h09, 8'h0a, 8'h0b, 8'h0c, 8'h0d, 8'h0e, 8'h0f};
  endfunction
endclass

// Same sum, but the target value matches nothing: must stay UNSAT.
class ItemMemberSumIndexUnsat;
  ItemElem q[$];
  bit [7:0] pool[16];
  constraint c { q.sum() with (pool[item.memb]) == 8'hFF; }
  function new();
    automatic ItemElem e = new;
    e.memb = 0;
    q.push_back(e);
    pool = '{8'h00, 8'h01, 8'h02, 8'h03, 8'h04, 8'h05, 8'h06, 8'h07,
             8'h08, 8'h09, 8'h0a, 8'h0b, 8'h0c, 8'h0d, 8'h0e, 8'h0f};
  endfunction
endclass

class Inner;
  bit [3:0] memb;
endclass
class Elem;
  bit [3:0] memb;
  bit [3:0] arr[2];
  int d[$];
  Inner h;
  function new(bit [3:0] v);
    h = new;
    memb = v;
    arr[1] = v;
    h.memb = v;
    repeat (int'(v)) d.push_back(0);
  endfunction
endclass

// Each sum below is 5 over the elements made, and 6 once bump() adds another
class Base;
  Elem q[$];
  bit [7:0] pool[16];
  rand bit [7:0] x;
  function void add(bit [3:0] v);
    automatic Elem e = new(v);
    q.push_back(e);
  endfunction
  function new();
    add(2);
    add(3);
    foreach (pool[i]) pool[i] = 8'(i);
  endfunction
  function void bump();
    add(1);
  endfunction
endclass
class SumCast extends Base;
  constraint c { q.sum() with (8'(item.memb)) == 8'd5; }
endclass
class SumElem extends Base;
  constraint c { q.sum() with (int'(item.arr[1])) == 5; }
endclass
class SumPoolElem extends Base;
  constraint c { q.sum() with (pool[item.arr[1]]) == 8'd5; }
endclass
class SumNested extends Base;
  constraint c { q.sum() with (int'(item.h.memb)) == 5; }
endclass
class SumSize extends Base;
  constraint c { q.sum() with (item.d.size()) == 5; }
endclass
class SumRand extends Base;
  constraint c { x == (q.sum() with (pool[item.memb])); }
endclass
class SumGuard extends Base;
  constraint c {
    if ((q.sum() with (int'(item.memb))) == 5) x == 8'd7;
    else x == 8'd9;
  }
endclass

// The object read chosen by the item in a ?: of its handle path: element 2
// reads the first object, 3 the second, a later 1 the first again
class SumCondIndex;
  int qi[$];
  Inner objs[2];
  constraint c { qi.sum() with (int'(objs[item > 2 ? 1 : 0].memb)) == 5; }
  function new();
    qi = '{2, 3};
    foreach (objs[i]) objs[i] = new;
    objs[0].memb = 1;
    objs[1].memb = 4;
  endfunction
endclass

module t;
  initial begin
    int randomize_result;
    ItemMemberSumIndex ims_obj;
    ItemMemberSumIndexUnsat ims_u_obj;
    SumCast cast_obj;
    SumElem elem_obj;
    SumPoolElem pool_elem_obj;
    SumNested nested_obj;
    SumSize size_obj;
    SumRand rand_obj;
    SumGuard guard_obj;
    SumCondIndex cond_obj;

    ims_obj = new;
    randomize_result = ims_obj.randomize();
    `checkd(randomize_result, 1);

    ims_u_obj = new;
    randomize_result = ims_u_obj.randomize();
    `checkd(randomize_result, 0);

    cast_obj = new;
    randomize_result = cast_obj.randomize();
    `checkd(randomize_result, 1);
    cast_obj.bump();
    randomize_result = cast_obj.randomize();
    `checkd(randomize_result, 0);

    elem_obj = new;
    randomize_result = elem_obj.randomize();
    `checkd(randomize_result, 1);
    elem_obj.bump();
    randomize_result = elem_obj.randomize();
    `checkd(randomize_result, 0);

    pool_elem_obj = new;
    randomize_result = pool_elem_obj.randomize();
    `checkd(randomize_result, 1);
    pool_elem_obj.bump();
    randomize_result = pool_elem_obj.randomize();
    `checkd(randomize_result, 0);

    nested_obj = new;
    randomize_result = nested_obj.randomize();
    `checkd(randomize_result, 1);
    nested_obj.bump();
    randomize_result = nested_obj.randomize();
    `checkd(randomize_result, 0);

    size_obj = new;
    randomize_result = size_obj.randomize();
    `checkd(randomize_result, 1);
    size_obj.bump();
    randomize_result = size_obj.randomize();
    `checkd(randomize_result, 0);

    rand_obj = new;
    randomize_result = rand_obj.randomize();
    `checkd(randomize_result, 1);
    `checkd(rand_obj.x, 5);
    rand_obj.bump();
    randomize_result = rand_obj.randomize();
    `checkd(randomize_result, 1);
    `checkd(rand_obj.x, 6);

    guard_obj = new;
    randomize_result = guard_obj.randomize();
    `checkd(randomize_result, 1);
    `checkd(guard_obj.x, 7);
    guard_obj.bump();
    randomize_result = guard_obj.randomize();
    `checkd(randomize_result, 1);
    `checkd(guard_obj.x, 9);

    cond_obj = new;
    randomize_result = cond_obj.randomize();
    `checkd(randomize_result, 1);
    cond_obj.qi.push_back(1);
    randomize_result = cond_obj.randomize();
    `checkd(randomize_result, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
