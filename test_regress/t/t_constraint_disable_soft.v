// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 18.5.13.2: a disable soft removes the soft constraints of its variable only

class Vars;
  rand bit [7:0] x;
  rand bit [7:0] xx;
  rand bit [7:0] y;
  constraint c {
    soft x < 10;
    soft xx < 10;
    soft y < 10;
  }
endclass

class Inner;
  rand bit [7:0] x;
  rand bit [7:0] y;
endclass

class Holder;
  rand Inner o;
  rand Inner p;
  rand bit [7:0] x;
  constraint c {
    soft o.x < 10;
    soft o.y < 10;
    soft p.x < 10;
    soft x < 10;
  }
  function new;
    o = new;
    p = new;
  endfunction
endclass

class Elem;
  rand bit [7:0] x;
  rand Inner in;
  function new;
    in = new;
  endfunction
endclass

class Elems;
  rand Elem items[2];
  rand bit [7:0] y;
  bit k = 1;
  constraint c {
    soft items[0].x < 10;
    soft items[0].in.x < 10;
    soft items[k].x < 10;
    soft y < 10;
    items[1].in.x != 255;
  }
  function new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class ElemsLoop;
  rand Elem items[3];
  rand Elem keyed[int];
  rand bit [7:0] y;
  constraint c {
    foreach (items[i]) soft items[i].x < 10;
    soft keyed[5].x < 10;
    soft keyed[6].x < 10;
    soft y < 10;
  }
  function new;
    foreach (items[i]) items[i] = new;
    keyed[5] = new;
    keyed[6] = new;
  endfunction
endclass

class ElemsQueue;
  rand Elem dq[$];
  rand Elem items[2];
  rand bit r;
  rand bit [7:0] y;
  constraint c {
    soft dq[0].x < 10;
    soft dq[1].x < 10;
    soft items[0].x < 10;
    soft y < 10;
  }
  function new;
    Elem elem;
    repeat (2) begin
      elem = new;
      dq.push_back(elem);
    end
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class Lanes;
  rand Elem left[2];
  rand Elem right[2];
  function new;
    foreach (left[i]) left[i] = new;
    foreach (right[i]) right[i] = new;
  endfunction
endclass

class LanesHolder;
  rand Lanes lanes;
  constraint c {
    soft lanes.left[0].x < 10;
    soft lanes.right[0].x < 10;
  }
  function new;
    lanes = new;
  endfunction
endclass

class ElemsHolder;
  rand Elems e;
  rand bit [7:0] y;
  constraint c {
    soft e.items[1].x < 10;
    soft y < 10;
  }
  function new;
    e = new;
  endfunction
endclass

module t;
  localparam int N = 200;

  initial begin
    begin
      // Test: other variables keep their soft constraints, also one whose name contains the
      // disabled one's
      automatic Vars vars = new;
      automatic int in_range = 0;
      automatic int randomize_result;
      vars.srandom(1);
      repeat (N) begin
        randomize_result = vars.randomize() with {disable soft x;};
        `checkd(randomize_result, 1);
        `checkd(vars.xx < 10, 1);
        `checkd(vars.y < 10, 1);
        in_range += int'(vars.x < 10);
      end
      `check_range(in_range, 1, 25);
    end
    begin
      // Test: a member keeps its soft constraints when another member of its object, a member
      // of the same name of another object, or a variable of that name is disabled
      automatic Holder holder = new;
      automatic int in_range = 0;
      automatic int randomize_result;
      holder.srandom(2);
      repeat (N) begin
        randomize_result = holder.randomize() with {disable soft o.x;};
        `checkd(randomize_result, 1);
        `checkd(holder.o.y < 10, 1);
        `checkd(holder.p.x < 10, 1);
        `checkd(holder.x < 10, 1);
        in_range += int'(holder.o.x < 10);
      end
      `check_range(in_range, 1, 25);
    end
    begin
      // Test: a member of an array element, directly or under other members, or by a
      // non-constant index; the soft constraints of other variables stay, also those of the
      // members of the array's other elements
      automatic Elems elems = new;
      automatic ElemsHolder holder = new;
      automatic LanesHolder lanes = new;
      automatic int in_range[5] = '{default: 0};
      automatic int randomize_result;
      elems.srandom(3);
      holder.srandom(4);
      lanes.srandom(7);
      repeat (N) begin
        randomize_result = elems.randomize() with {disable soft items[0].x;};
        `checkd(randomize_result, 1);
        `checkd(elems.y < 10, 1);
        `checkd(elems.items[0].in.x < 10, 1);
        `checkd(elems.items[1].x < 10, 1);
        in_range[0] += int'(elems.items[0].x < 10);
        randomize_result = elems.randomize() with {disable soft items[0].in.x;};
        `checkd(randomize_result, 1);
        `checkd(elems.y < 10, 1);
        `checkd(elems.items[0].x < 10, 1);
        in_range[1] += int'(elems.items[0].in.x < 10);
        randomize_result = elems.randomize() with {disable soft items[1].x;};
        `checkd(randomize_result, 1);
        `checkd(elems.y < 10, 1);
        `checkd(elems.items[0].x < 10, 1);
        in_range[2] += int'(elems.items[1].x < 10);
        randomize_result = holder.randomize() with {disable soft e.items[1].x;};
        `checkd(randomize_result, 1);
        `checkd(holder.y < 10, 1);
        in_range[3] += int'(holder.e.items[1].x < 10);
        randomize_result = lanes.randomize() with {disable soft lanes.left[0].x;};
        `checkd(randomize_result, 1);
        `checkd(lanes.lanes.right[0].x < 10, 1);
        in_range[4] += int'(lanes.lanes.left[0].x < 10);
      end
      foreach (in_range[i]) `check_range(in_range[i], 1, 25);
    end
    begin
      // Test: elements of a constraint foreach and of an associative array
      automatic ElemsLoop loop = new;
      automatic int in_range[2] = '{default: 0};
      automatic int randomize_result;
      loop.srandom(5);
      repeat (N) begin
        randomize_result = loop.randomize() with {disable soft items[1].x;};
        `checkd(randomize_result, 1);
        `checkd(loop.items[0].x < 10, 1);
        `checkd(loop.items[2].x < 10, 1);
        `checkd(loop.keyed[5].x < 10, 1);
        `checkd(loop.y < 10, 1);
        in_range[0] += int'(loop.items[1].x < 10);
        randomize_result = loop.randomize() with {disable soft keyed[6].x;};
        `checkd(randomize_result, 1);
        `checkd(loop.keyed[5].x < 10, 1);
        `checkd(loop.items[1].x < 10, 1);
        `checkd(loop.y < 10, 1);
        in_range[1] += int'(loop.keyed[6].x < 10);
      end
      foreach (in_range[i]) `check_range(in_range[i], 1, 25);
    end
    begin
      // Test: a member of a queue element, or by a random index, is disabled by its array, so
      // with those of the other elements' members
      automatic ElemsQueue queue = new;
      automatic int in_range[2] = '{default: 0};
      automatic int randomize_result;
      queue.srandom(6);
      repeat (N) begin
        randomize_result = queue.randomize() with {disable soft dq[0].x;};
        `checkd(randomize_result, 1);
        `checkd(queue.items[0].x < 10, 1);
        `checkd(queue.y < 10, 1);
        in_range[0] += int'(queue.dq[0].x < 10);
        randomize_result = queue.randomize() with {disable soft items[r].x;};
        `checkd(randomize_result, 1);
        `checkd(queue.dq[0].x < 10, 1);
        `checkd(queue.y < 10, 1);
      end
      `check_range(in_range[0], 1, 25);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
